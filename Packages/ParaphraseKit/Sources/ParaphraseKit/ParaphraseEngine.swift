import Foundation

/// The engine the app calls: it resolves a model on an OpenAI-compatible server, prepares the
/// selected text, streams the rewrite and cleans it up.
///
/// Only `ParaphraseError` values escape its methods.
public actor ParaphraseEngine {
    /// Where requests go and how they are sampled. Change it with `setConfiguration(_:)`.
    public private(set) var configuration: ServerConfiguration

    private let session: URLSession
    private var cachedModel: ServerModel?
    /// Bumped on every configuration change, so a lookup that began under an older one does not
    /// fill the cache.
    private var generation = 0

    /// Creates an engine for `configuration`.
    public init(configuration: ServerConfiguration = ServerConfiguration()) {
        self.configuration = configuration
        self.session = .shared
    }

    init(configuration: ServerConfiguration, session: URLSession) {
        self.configuration = configuration
        self.session = session
    }

    /// Replaces the configuration and drops the cached model.
    public func setConfiguration(_ configuration: ServerConfiguration) {
        self.configuration = configuration
        generation += 1
        cachedModel = nil
    }

    // MARK: Models

    /// Every model the server lists, for a settings picker.
    public func availableModels() async throws(ParaphraseError) -> [ServerModel] {
        try await client.listModels()
    }

    /// The models among `availableModels()` that can chat.
    public func chatModels() async throws(ParaphraseError) -> [ServerModel] {
        try await availableModels().filter(OpenAIClient.isChatModel)
    }

    /// Checks the server and the model choice, and never throws. Errors other than the four
    /// statuses (for example an unreadable model list or an HTTP error) are reported as
    /// `.unreachable` with the error's description as the reason.
    public func checkConnection() async -> ConnectionStatus {
        let baseURL = configuration.baseURL
        do {
            return .ready(model: try await resolvedModel())
        } catch {
            switch error {
            case .serverUnreachable:
                return .unreachable(
                    baseURL: baseURL, reason: "Nothing answered. Check that the server is running.")
            case .modelNotOffered(let requested, let offered):
                return .modelNotOffered(requested: requested, offered: offered)
            case .noChatModel(let offered):
                return .noChatModel(offered: offered)
            default:
                return .unreachable(
                    baseURL: baseURL, reason: error.errorDescription ?? "\(error)")
            }
        }
    }

    /// The model requests will use: the configured one if the server offers it, else the first
    /// chat model. The answer is cached until the configuration changes or a request fails to
    /// reach the server or finds the model gone.
    public func resolvedModel() async throws(ParaphraseError) -> ServerModel {
        if let cachedModel { return cachedModel }
        let started = generation
        let model = try await resolve(configuration)
        if started == generation { cachedModel = model }
        return model
    }

    /// The longest input the resolved model accepts, in estimated tokens.
    public func maxInputTokens() async throws(ParaphraseError) -> Int {
        Self.maxInput(for: try await resolvedModel())
    }

    /// The token estimate the engine uses for `text`, so the UI can warn before sending.
    public nonisolated static func estimatedTokens(for text: String) -> Int {
        InputPreparation.estimateTokens(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: Paraphrasing

    /// Streams the cleaned paraphrase as deltas. Concatenated, they are the final text, with
    /// the input's leading and trailing whitespace carried over. The stream fails with a
    /// `ParaphraseError`. Cancelling the consumer cancels the request.
    public nonisolated func paraphrase(
        _ text: String, mode: ParaphraseMode = .rephrase,
        translationLanguage: TranslationLanguage
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.run(
                        text, mode: mode, translationLanguage: translationLanguage,
                        continuation: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(
        _ text: String,
        mode: ParaphraseMode,
        translationLanguage: TranslationLanguage,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async throws(ParaphraseError) {
        // Empty input must never reach the server.
        _ = try InputPreparation.prepare(text, maxInputTokens: .max)
        let model = try await resolvedModel()
        let context = model.contextTokens ?? ParaphraseLimits.defaultContextTokens
        let input = try InputPreparation.prepare(text, maxInputTokens: Self.maxInput(for: model))
        let estimate = input.estimatedTokens
        // A translation can cost several real tokens per estimated one (English into Thai, Hindi
        // or Chinese), so Translate mode gets a larger share of the room.
        let wanted =
            mode == .translate ? max(512, estimate * 4 + 256) : max(256, estimate * 3 + 128)
        let maxTokens = max(
            64, min(context - ParaphraseLimits.promptOverheadTokens - estimate, wanted))
        let configuration = self.configuration
        let stream = client.streamChat(
            model: model.id,
            messages: PromptBuilder.messages(
                for: input.core, mode: mode, translationLanguage: translationLanguage),
            sampling: configuration.sampling,
            maxTokens: maxTokens)
        var cleaner = StreamingOutputCleaner(input: input)
        var produced = false
        var truncated = false
        do {
            for try await delta in stream {
                let out = cleaner.feed(delta)
                if !out.isEmpty {
                    produced = true
                    continuation.yield(out)
                }
            }
        } catch {
            let mapped = OpenAIClient.map(error, baseURL: configuration.baseURL)
            // A cut-off answer still delivers what arrived, then fails.
            guard mapped == .outputTruncated else {
                throw await failed(error, configuration: configuration)
            }
            truncated = true
        }
        if Task.isCancelled { throw .cancelled }
        let rest = cleaner.finish()
        if !rest.isEmpty {
            produced = true
            continuation.yield(rest)
        }
        if truncated { throw .outputTruncated }
        if !produced { throw .requestFailed(status: nil, message: "The model returned no text.") }
    }

    // MARK: Helpers

    private var client: OpenAIClient {
        OpenAIClient(baseURL: configuration.baseURL, session: session)
    }

    private static func maxInput(for model: ServerModel) -> Int {
        ParaphraseLimits.maxInputTokens(
            contextTokens: model.contextTokens ?? ParaphraseLimits.defaultContextTokens)
    }

    private func resolve(_ configuration: ServerConfiguration) async throws(ParaphraseError)
        -> ServerModel
    {
        let client = OpenAIClient(baseURL: configuration.baseURL, session: session)
        let models: [ServerModel]
        do {
            models = try await client.listModels()
        } catch {
            if let name = configuration.modelName,
                case .requestFailed(let status?, _) = error, status == 404 || status == 405
            {
                return ServerModel(id: name)
            }
            throw error
        }
        let chat = models.filter(OpenAIClient.isChatModel)
        if let name = configuration.modelName {
            if let match = models.first(where: { $0.id == name }) { return match }
            throw .modelNotOffered(requested: name, offered: chat.map(\.id))
        }
        guard let first = chat.first else { throw .noChatModel(offered: models.map(\.id)) }
        return first
    }

    /// Maps a failure of the chat request, dropping the cached model when it may be stale.
    private func failed(_ error: Error, configuration: ServerConfiguration) async -> ParaphraseError
    {
        var mapped = OpenAIClient.map(error, baseURL: configuration.baseURL)
        switch mapped {
        case .serverUnreachable:
            cachedModel = nil
        case .modelNotOffered(let requested, let offered):
            cachedModel = nil
            if offered.isEmpty,
                let models = try? await OpenAIClient(
                    baseURL: configuration.baseURL, session: session
                ).listModels()
            {
                mapped = .modelNotOffered(
                    requested: requested,
                    offered: models.filter(OpenAIClient.isChatModel).map(\.id))
            }
        default:
            break
        }
        return mapped
    }
}
