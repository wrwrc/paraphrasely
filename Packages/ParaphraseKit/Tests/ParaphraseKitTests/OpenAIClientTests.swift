import Foundation
import Testing

@testable import ParaphraseKit

private let messages = [ChatMessage(role: .user, content: "Hi")]

private func chunk(_ content: String) -> String {
    "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"\(content)\"}}]}\n\n"
}

private func collect(_ client: OpenAIClient, model: String = "m") async throws -> [String] {
    var out: [String] = []
    for try await piece in client.streamChat(
        model: model, messages: messages, sampling: SamplingOptions(), maxTokens: 100)
    {
        out.append(piece)
    }
    return out
}

private func collectError(_ client: OpenAIClient, model: String = "m") async -> ParaphraseError? {
    do { _ = try await collect(client, model: model) } catch { return error as? ParaphraseError }
    return nil
}

// MARK: URLs

@Test(arguments: [
    "http://h:8000", "http://h:8000/", "http://h:8000/v1", "http://h:8000/v1/",
])
func endpointJoining(base: String) {
    let client = OpenAIClient(baseURL: URL(string: base)!, session: .shared)
    #expect(client.endpoint("models").absoluteString == "http://h:8000/v1/models")
    #expect(
        client.endpoint("chat/completions").absoluteString
            == "http://h:8000/v1/chat/completions")
}

// MARK: Models

@Test func parsesOmlxModelList() async throws {
    let stub = StubState()
    stub.chunks = [
        Data(
            """
            {"object":"list","data":[
            {"id":"gemma-4-12B-it-qat-OptiQ-4bit","object":"model","owned_by":"omlx",\
            "model_type":"vlm","max_model_len":16384},
            {"id":"gemma-4-12B-it-qat-OptiQ-4bit:gemma4","object":"model","owned_by":"omlx",\
            "model_type":"vlm","max_model_len":16384},
            {"id":"MarkItDown","object":"model","owned_by":"omlx","model_type":"markitdown",\
            "max_model_len":null}]}
            """.utf8)
    ]
    let models = try await stub.client.listModels()
    #expect(models.count == 3)
    #expect(models[0].contextTokens == 16384)
    #expect(models[0].modelType == "vlm")
    #expect(models.map(OpenAIClient.isChatModel) == [true, true, false])
    #expect(models[2].contextTokens == nil)
}

@Test func parsesPlainOpenAIModelList() async throws {
    let stub = StubState()
    stub.chunks = [Data(#"{"object":"list","data":[{"id":"mistral-7b","object":"model"}]}"#.utf8)]
    let models = try await stub.client.listModels()
    #expect(models == [ServerModel(id: "mistral-7b")])
    #expect(OpenAIClient.isChatModel(models[0]))
}

@Test func readsOtherContextFieldNames() throws {
    let json = """
        {"data":[{"id":"a","context_length":4096},{"id":"b","n_ctx":2048},
        {"id":"c","max_context_length":1000},{"id":"d","meta":{"n_ctx_train":32768}}]}
        """
    let models = try OpenAIClient.parseModels(Data(json.utf8))
    #expect(models.map(\.contextTokens) == [4096, 2048, 1000, 32768])
}

@Test(arguments: [
    ("text-embedding-3", nil, false), ("bge-reranker", nil, false), ("whisper-large", nil, false),
    ("Kokoro-TTS", nil, false), ("x", "embeddings", false), ("x", "ASR", false),
    ("x", "diffusion", false), ("x", "llm", true), ("qwen3", nil, true), ("x", "vlm", true),
])
func chatModelClassification(id: String, type: String?, expected: Bool) {
    #expect(OpenAIClient.isChatModel(ServerModel(id: id, modelType: type)) == expected)
}

@Test func listModelsUnreachable() async {
    let stub = StubState()
    stub.failure = URLError(.cannotConnectToHost)
    await #expect(throws: ParaphraseError.serverUnreachable(baseURL: stub.client.baseURL)) {
        try await stub.client.listModels()
    }
}

// MARK: Streaming

@Test func streamsDeltasAcrossSplitChunks() async throws {
    let stub = StubState()
    stub.sse(
        ": keep-alive\r\n\r\n"
            + "data: {\"choices\":[{\"delta\":{\"role\":\"assistant\",\"content\":\"\"}}]}\r\n\r\n"
            + "data: {\"choices\":[{\"delta\":{\"role\":\"assistant\"}}]}\n\n"
            + "data: {\"choices\":[{\"delta\":{\"content\":null}}]}\n\n"
            + chunk("Could ") + chunk("說") + chunk("!")
            + "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n"
            + "data: [DONE]\n\n",
        splitting: 7)
    #expect(try await collect(stub.client) == ["Could ", "說", "!"])
}

@Test func neverYieldsReasoningContent() async throws {
    let stub = StubState()
    stub.sse(
        "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"thinking\"}}]}\n\n"
            + "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"x\","
            + "\"content\":\"A\"}}]}\n\n"
            + "data: [DONE]\n\n")
    #expect(try await collect(stub.client) == ["A"])
}

@Test func endsWithoutDoneOrFinalBlankLine() async throws {
    let stub = StubState()
    stub.sse(chunk("A") + "data: {\"choices\":[{\"delta\":{\"content\":\"B\"}}]}")
    #expect(try await collect(stub.client) == ["A", "B"])
}

@Test func requestBodyAndHeaders() async throws {
    let stub = StubState()
    stub.sse("data: [DONE]\n\n")
    _ = try await stub.client.streamChat(
        model: "gemma", messages: messages,
        sampling: SamplingOptions(temperature: 0.5, topP: 0.9), maxTokens: 321
    ).reduce(into: []) { $0.append($1) }
    let request = try #require(stub.capturedRequests.first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.path == "/v1/chat/completions")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    #expect(request.value(forHTTPHeaderField: "Accept") == "text/event-stream")
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    let body = try #require(
        JSONSerialization.jsonObject(with: stub.capturedBodies[0]) as? [String: Any])
    #expect(body["model"] as? String == "gemma")
    #expect(body["stream"] as? Bool == true)
    #expect(body["max_tokens"] as? Int == 321)
    #expect(body["temperature"] as? Double == 0.5)
    #expect(body["top_p"] as? Double == 0.9)
    #expect(body["seed"] as? UInt32 != nil)
    let kwargs = body["chat_template_kwargs"] as? [String: Any]
    #expect(kwargs?["enable_thinking"] as? Bool == false)
    let sent = body["messages"] as? [[String: String]]
    #expect(sent == [["role": "user", "content": "Hi"]])
}

@Test func requestsGetDifferentSeeds() async throws {
    let stub = StubState()
    stub.sse("data: [DONE]\n\n")
    for _ in 0..<2 { _ = try await collect(stub.client) }
    let seeds = try stub.capturedBodies.map {
        try #require(JSONSerialization.jsonObject(with: $0) as? [String: Any])["seed"] as? UInt32
    }
    #expect(seeds.count == 2)
    #expect(seeds[0] != seeds[1])
}

// MARK: Errors

@Test func refusedConnectionIsUnreachable() async {
    let stub = StubState()
    stub.failure = URLError(.cannotConnectToHost)
    #expect(await collectError(stub.client) == .serverUnreachable(baseURL: stub.client.baseURL))
}

@Test func serverErrorUsesJSONMessage() async {
    let stub = StubState()
    stub.status = 500
    stub.sse(#"{"error":{"message":"out of memory","type":"server_error"}}"#)
    #expect(
        await collectError(stub.client)
            == .requestFailed(status: 500, message: "out of memory"))
}

@Test func plainTextBodyIsTruncated() async {
    let stub = StubState()
    stub.status = 502
    stub.sse(String(repeating: "x", count: 1000))
    guard case .requestFailed(502, let message)? = await collectError(stub.client) else {
        Issue.record("wrong error")
        return
    }
    #expect(message.count <= 301)
}

@Test func detailFieldIsUsed() async {
    let stub = StubState()
    stub.status = 422
    stub.sse(#"{"detail":"bad field"}"#)
    #expect(await collectError(stub.client) == .requestFailed(status: 422, message: "bad field"))
}

@Test func missingModelIs404ModelNotOffered() async {
    let stub = StubState()
    stub.status = 404
    stub.sse(#"{"error":{"message":"The model `nope` does not exist","code":"model_not_found"}}"#)
    #expect(
        await collectError(stub.client, model: "nope")
            == .modelNotOffered(requested: "nope", offered: []))
}

@Test func other404IsRequestFailed() async {
    let stub = StubState()
    stub.status = 404
    stub.sse(#"{"detail":"Not Found"}"#)
    #expect(await collectError(stub.client) == .requestFailed(status: 404, message: "Not Found"))
}

@Test func midStreamErrorEvent() async {
    let stub = StubState()
    stub.sse(chunk("A") + "data: {\"error\":{\"message\":\"boom\"}}\n\n")
    var got: [String] = []
    do {
        for try await piece in stub.client.streamChat(
            model: "m", messages: messages, sampling: SamplingOptions(), maxTokens: 10)
        {
            got.append(piece)
        }
        Issue.record("expected an error")
    } catch {
        #expect(error as? ParaphraseError == .requestFailed(status: nil, message: "boom"))
    }
    #expect(got == ["A"])
}

// MARK: Cancellation

@Test func cancellingConsumerClosesConnection() async throws {
    let stub = StubState()
    stub.sse(chunk("A"))
    stub.hold = true
    let client = stub.client
    let first = Mutex()
    let task = Task {
        var count = 0
        do {
            for try await _ in client.streamChat(
                model: "m", messages: messages, sampling: SamplingOptions(), maxTokens: 10)
            {
                count += 1
                first.signal()
            }
        } catch {}
        return count
    }
    await first.wait()
    let start = ContinuousClock.now
    task.cancel()
    let count = await task.value
    #expect(count == 1)
    #expect(ContinuousClock.now - start < .seconds(1))
    for _ in 0..<50 where stub.stopLoadingCount == 0 {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(stub.stopLoadingCount >= 1)
}

@Test func breakingOutOfIterationClosesConnection() async throws {
    let stub = StubState()
    stub.sse(chunk("A"))
    stub.hold = true
    for try await _ in stub.client.streamChat(
        model: "m", messages: messages, sampling: SamplingOptions(), maxTokens: 10)
    { break }
    for _ in 0..<50 where stub.stopLoadingCount == 0 {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(stub.stopLoadingCount >= 1)
}

/// A one-shot signal a test can wait on.
private final class Mutex: @unchecked Sendable {
    // @unchecked: `fired` and `waiter` are guarded by `lock`.
    private let lock = NSLock()
    private var fired = false
    private var waiter: CheckedContinuation<Void, Never>?

    func signal() {
        let waiter = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            fired = true
            defer { self.waiter = nil }
            return self.waiter
        }
        waiter?.resume()
    }

    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let ready = lock.withLock { () -> Bool in
                if fired { return true }
                waiter = continuation
                return false
            }
            if ready { continuation.resume() }
        }
    }
}

// MARK: Truncation

private func finish(_ reason: String) -> String {
    "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"\(reason)\"}]}\n\ndata: [DONE]\n\n"
}

@Test func lengthFinishThrowsOutputTruncatedAfterDeltas() async {
    let stub = StubState()
    stub.sse(chunk("A") + chunk("B") + finish("length"))
    var out: [String] = []
    do {
        for try await piece in stub.client.streamChat(
            model: "m", messages: messages, sampling: SamplingOptions(), maxTokens: 100)
        {
            out.append(piece)
        }
        Issue.record("expected an error")
    } catch {
        #expect(error as? ParaphraseError == .outputTruncated)
    }
    #expect(out == ["A", "B"])
}

@Test func lengthWithoutDoneStillThrows() async {
    let stub = StubState()
    stub.sse(chunk("A") + "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"length\"}]}")
    #expect(await collectError(stub.client) == .outputTruncated)
}

@Test func stopFinishIsNormal() async throws {
    let stub = StubState()
    stub.sse(chunk("A") + chunk("B") + finish("stop"))
    #expect(try await collect(stub.client) == ["A", "B"])
}
