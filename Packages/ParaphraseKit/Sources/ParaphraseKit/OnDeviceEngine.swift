import Foundation
import FoundationModels

/// The engine for Apple's on-device model: it prepares the selected text, streams the rewrite
/// and cleans it up exactly as `ParaphraseEngine` does, with no server in between.
///
/// Only `ParaphraseError` values escape the stream.
public final class OnDeviceEngine: Sendable {
    private let model: any OnDeviceModel
    private let sampling: SamplingOptions
    private let maxOutputTokens: Int?

    /// Creates an engine over the system's model, or over one that reports itself unavailable
    /// when macOS is older than 27. `maxOutputTokens` lowers the output limit (a testing aid);
    /// the app does not pass it.
    public init(sampling: SamplingOptions = SamplingOptions(), maxOutputTokens: Int? = nil) {
        if #available(macOS 27, *) {
            self.model = FoundationOnDeviceModel()
        } else {
            self.model = TooOldOnDeviceModel()
        }
        self.sampling = sampling
        self.maxOutputTokens = maxOutputTokens
    }

    init(model: any OnDeviceModel, sampling: SamplingOptions, maxOutputTokens: Int? = nil) {
        self.model = model
        self.sampling = sampling
        self.maxOutputTokens = maxOutputTokens
    }

    /// Whether this macOS can run the on-device model at all (macOS 27 or later). Asks no model.
    public static var isSystemSupported: Bool {
        if #available(macOS 27, *) { true } else { false }
    }

    /// Whether the model can be used now, and if not, why.
    public func availability() -> OnDeviceAvailability { model.availability }

    /// The model's context, in tokens.
    public var contextTokens: Int { model.contextSize }

    /// Whether the model lists `language` as supported.
    public func supports(_ language: TranslationLanguage) -> Bool {
        model.supportsLocale(identifier: language.rawValue)
    }

    // MARK: Paraphrasing

    /// Streams the cleaned paraphrase as deltas. Concatenated, they are the final text, with
    /// the input's leading and trailing whitespace carried over. The stream fails with a
    /// `ParaphraseError`. Cancelling the consumer cancels the request.
    public func paraphrase(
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
        // Empty input must never reach the model.
        _ = try InputPreparation.prepare(text, maxInputTokens: .max)
        if case .unavailable(let reason) = model.availability {
            throw .onDeviceUnavailable(reason)
        }
        let context = model.contextSize
        let maxInput = ParaphraseLimits.maxInputTokens(contextTokens: context, mode: mode)
        let input = try InputPreparation.prepare(text, maxInputTokens: maxInput)
        var limit = ParaphraseLimits.maxOutputTokens(
            estimatedInputTokens: input.estimatedTokens, contextTokens: context, mode: mode)
        if let maxOutputTokens { limit = min(limit, maxOutputTokens) }
        let messages = PromptBuilder.messages(
            for: input.core, mode: mode, translationLanguage: translationLanguage)
        let request = OnDeviceRequest(
            instructions: messages[0].content,
            prompt: messages[1].content,
            temperature: sampling.temperature,
            probabilityThreshold: sampling.topP,
            seed: UInt64.random(in: .min ... .max),
            maximumResponseTokens: limit)

        var cleaner = StreamingOutputCleaner(input: input)
        var previous = ""
        var previousCount = 0
        var yielded = ""
        var diverged = false
        var outputTokens = 0
        do {
            for try await snapshot in model.streamResponse(request) {
                outputTokens = snapshot.outputTokens
                let scalars = snapshot.content.unicodeScalars
                if !diverged, scalars.starts(with: previous.unicodeScalars) {
                    let rest = String(String.UnicodeScalarView(scalars.dropFirst(previousCount)))
                    let out = cleaner.feed(rest)
                    if !out.isEmpty {
                        yielded += out
                        continuation.yield(out)
                    }
                } else {
                    // The reply was revised: the deltas can no longer be trusted.
                    diverged = true
                }
                previous = snapshot.content
                previousCount = scalars.count
            }
        } catch {
            throw Self.map(error, estimatedTokens: input.estimatedTokens, limit: maxInput)
        }
        if Task.isCancelled { throw .cancelled }
        if diverged {
            let whole = StreamingOutputCleaner.clean(previous, input: input)
            guard whole.unicodeScalars.starts(with: yielded.unicodeScalars) else {
                throw .requestFailed(
                    status: nil,
                    message: "Apple's model revised text it had already sent. Try again.")
            }
            let rest = String(
                String.UnicodeScalarView(
                    whole.unicodeScalars.dropFirst(yielded.unicodeScalars.count)))
            if !rest.isEmpty {
                yielded += rest
                continuation.yield(rest)
            }
        } else {
            let rest = cleaner.finish()
            if !rest.isEmpty {
                yielded += rest
                continuation.yield(rest)
            }
        }
        // The framework ends a reply cut off at the limit without an error.
        if outputTokens >= limit { throw .outputTruncated }
        if yielded.isEmpty {
            throw .requestFailed(status: nil, message: "The model returned no text.")
        }
    }

    /// Maps what the model's stream threw to the error the engine reports.
    static func map(_ error: Error, estimatedTokens: Int, limit: Int) -> ParaphraseError {
        if let error = error as? ParaphraseError { return error }
        if error is CancellationError || Task.isCancelled { return .cancelled }
        if #available(macOS 27, *), let error = error as? LanguageModelError {
            if let mapped = mapLanguageModelError(error) { return mapped }
            if isContextSizeExceeded(error) {
                return .inputTooLong(estimatedTokens: estimatedTokens, limit: limit)
            }
        }
        return .requestFailed(status: nil, message: error.localizedDescription)
    }
}
