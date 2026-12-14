import Foundation

/// A client for the parts of an OpenAI-compatible server the engine uses. It only ever talks to
/// `baseURL`, and only `ParaphraseError` values escape it.
struct OpenAIClient: Sendable {
    let baseURL: URL
    let session: URLSession

    init(baseURL: URL, session: URLSession) {
        self.baseURL = baseURL
        self.session = session
    }

    // MARK: URLs

    /// `baseURL` plus `/v1/<path>`, whether or not `baseURL` ends in `/` or already in `/v1`.
    func endpoint(_ path: String) -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return baseURL.appending(path: "v1").appending(path: path)
        }
        var base = components.path
        while base.hasSuffix("/") { base.removeLast() }
        if !base.hasSuffix("/v1") { base += "/v1" }
        components.path = base + "/" + path
        return components.url ?? baseURL.appending(path: "v1").appending(path: path)
    }

    // MARK: Models

    func listModels() async throws(ParaphraseError) -> [ServerModel] {
        var request = URLRequest(url: endpoint("models"), timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw Self.map(error, baseURL: baseURL)
        }
        guard let http = response as? HTTPURLResponse else {
            throw .requestFailed(status: nil, message: "The server did not answer over HTTP.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.failure(status: http.statusCode, body: data, model: nil)
        }
        return try Self.parseModels(data)
    }

    static func parseModels(_ data: Data) throws(ParaphraseError) -> [ServerModel] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["data"] as? [[String: Any]]
        else {
            throw .requestFailed(status: nil, message: "The server's model list was unreadable.")
        }
        return list.compactMap { entry in
            guard let id = entry["id"] as? String else { return nil }
            return ServerModel(
                id: id,
                modelType: entry["model_type"] as? String,
                contextTokens: contextLength(of: entry)
            )
        }
    }

    private static func contextLength(of entry: [String: Any]) -> Int? {
        for key in ["max_model_len", "context_length", "max_context_length", "n_ctx"] {
            if let value = integer(entry[key]) { return value }
        }
        if let meta = entry["meta"] as? [String: Any] { return integer(meta["n_ctx_train"]) }
        return nil
    }

    private static func integer(_ value: Any?) -> Int? {
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            return number.intValue
        }
        return nil
    }

    /// Whether a model can be asked to chat: false for embedding, rerank, speech, image and
    /// document-conversion models.
    static func isChatModel(_ model: ServerModel) -> Bool {
        let nonChatTypes: Set<String> = [
            "markitdown", "embedding", "embeddings", "rerank", "reranker", "tts", "stt", "asr",
            "audio", "whisper", "image", "diffusion",
        ]
        if let type = model.modelType?.lowercased(), nonChatTypes.contains(type) { return false }
        let id = model.id.lowercased()
        let markers = ["embed", "rerank", "whisper", "tts", "markitdown"]
        return !markers.contains { id.contains($0) }
    }

    // MARK: Chat

    /// Streams the content deltas of a chat completion. Reasoning deltas and empty ones are
    /// skipped. Ending the iteration or cancelling its task closes the connection.
    func streamChat(
        model: String,
        messages: [ChatMessage],
        sampling: SamplingOptions,
        maxTokens: Int
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let request = try makeChatRequest(
                        model: model, messages: messages, sampling: sampling, maxTokens: maxTokens)
                    try await run(request, model: model, continuation: continuation)
                    continuation.finish()
                } catch {
                    let mapped = Self.map(error, baseURL: baseURL)
                    continuation.finish(throwing: Task.isCancelled ? .cancelled : mapped)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func makeChatRequest(
        model: String,
        messages: [ChatMessage],
        sampling: SamplingOptions,
        maxTokens: Int
    ) throws(ParaphraseError) -> URLRequest {
        let body: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] },
            "stream": true,
            "temperature": sampling.temperature,
            "top_p": sampling.topP,
            "max_tokens": maxTokens,
            "seed": UInt32.random(in: .min ... .max),
            "chat_template_kwargs": ["enable_thinking": false],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else {
            throw .requestFailed(status: nil, message: "The request could not be encoded.")
        }
        var request = URLRequest(url: endpoint("chat/completions"), timeoutInterval: 600)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        return request
    }

    private func run(
        _ request: URLRequest,
        model: String,
        continuation: AsyncThrowingStream<String, Error>.Continuation
    ) async throws {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ParaphraseError.requestFailed(
                status: nil, message: "The server did not answer over HTTP.")
        }
        guard (200..<300).contains(http.statusCode) else {
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                if body.count >= 65_536 { break }
            }
            throw Self.failure(status: http.statusCode, body: body, model: model)
        }
        var parser = SSEParser()
        var finishReason: String?
        for try await byte in bytes {
            for payload in parser.feed(CollectionOfOne(byte)) {
                if try Self.handle(payload, continuation, &finishReason) {
                    try Self.checkComplete(finishReason)
                    return
                }
            }
        }
        for payload in parser.finish() {
            if try Self.handle(payload, continuation, &finishReason) { break }
        }
        try Self.checkComplete(finishReason)
    }

    /// A generation that stopped at the token limit is cut off, not finished.
    private static func checkComplete(_ finishReason: String?) throws {
        if finishReason == "length" { throw ParaphraseError.outputTruncated }
    }

    /// Handles one event; returns true at `[DONE]`.
    private static func handle(
        _ payload: String,
        _ continuation: AsyncThrowingStream<String, Error>.Continuation,
        _ finishReason: inout String?
    ) throws -> Bool {
        let text = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if text == "[DONE]" { return true }
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        if let error = object["error"] {
            throw ParaphraseError.requestFailed(status: nil, message: errorMessage(error) ?? text)
        }
        guard let choices = object["choices"] as? [[String: Any]] else { return false }
        if let reason = choices.first?["finish_reason"] as? String { finishReason = reason }
        guard let delta = choices.first?["delta"] as? [String: Any],
              let content = delta["content"] as? String, !content.isEmpty
        else { return false }
        continuation.yield(content)
        return false
    }

    // MARK: Errors

    /// Maps anything thrown while talking to the server to a `ParaphraseError`.
    static func map(_ error: Error, baseURL: URL) -> ParaphraseError {
        if let error = error as? ParaphraseError { return error }
        if error is CancellationError { return .cancelled }
        if let error = error as? URLError {
            switch error.code {
            case .cancelled:
                return .cancelled
            case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .timedOut,
                 .notConnectedToInternet, .networkConnectionLost:
                return .serverUnreachable(baseURL: baseURL)
            default:
                return .requestFailed(status: nil, message: error.localizedDescription)
            }
        }
        return .requestFailed(status: nil, message: error.localizedDescription)
    }

    /// The error for a non-2xx answer, using the server's own message.
    static func failure(status: Int, body: Data, model: String?) -> ParaphraseError {
        let message = bodyMessage(body)
        if status == 404, let model {
            let lower = message.lowercased()
            if lower.contains("model"),
               ["not exist", "not found", "unknown", "no such", "not available"]
                   .contains(where: lower.contains) {
                return .modelNotOffered(requested: model, offered: [])
            }
        }
        return .requestFailed(status: status, message: message)
    }

    private static func bodyMessage(_ body: Data) -> String {
        if let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
            if let error = object["error"], let message = errorMessage(error) { return message }
            if let detail = object["detail"] as? String, !detail.isEmpty { return detail }
            if let message = object["message"] as? String, !message.isEmpty { return message }
        }
        let text = String(decoding: body, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "The server sent no details." }
        return text.count > 300 ? String(text.prefix(300)) + "…" : text
    }

    private static func errorMessage(_ error: Any) -> String? {
        if let text = error as? String { return text }
        if let object = error as? [String: Any], let message = object["message"] as? String {
            return message
        }
        return nil
    }
}
