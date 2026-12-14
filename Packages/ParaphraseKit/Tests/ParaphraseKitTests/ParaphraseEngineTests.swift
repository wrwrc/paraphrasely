import Foundation
import Testing

@testable import ParaphraseKit

// MARK: Routed stub

/// A stubbed host that answers `/v1/models` and `/v1/chat/completions` separately and counts
/// the requests of each. One per test, keyed by a unique host name.
private final class RoutedStub: @unchecked Sendable {
    // @unchecked: all mutable state is guarded by `lock`.
    private let lock = NSLock()
    private var paths: [String] = []
    private var bodies: [Data] = []

    let host = "engine-\(UUID().uuidString.lowercased()).test"
    var modelsStatus = 200
    var modelsBody = Data()
    var modelsFailure: URLError?
    var chatStatus = 200
    var chatChunks: [Data] = []
    var chatFailure: URLError?
    var chatHold = false

    init() { RoutedProtocol.register(self) }
    deinit { RoutedProtocol.unregister(host) }

    var requestedPaths: [String] { lock.withLock { paths } }
    var chatRequests: Int { requestedPaths.filter { $0.hasSuffix("/chat/completions") }.count }
    func record(_ path: String) { lock.withLock { paths.append(path) } }
    func recordChatBody(_ body: Data) { lock.withLock { bodies.append(body) } }

    /// The JSON bodies of the chat requests, in order.
    var chatBodies: [[String: Any]] {
        lock.withLock { bodies }.compactMap {
            try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
        }
    }

    var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RoutedProtocol.self]
        return URLSession(configuration: config)
    }

    func engine(model: String? = nil) -> ParaphraseEngine {
        ParaphraseEngine(
            configuration: ServerConfiguration(
                baseURL: URL(string: "http://\(host)")!, modelName: model),
            session: session)
    }

    func answer(_ text: String...) {
        chatChunks =
            text.map { piece in
                let json = try! JSONSerialization.data(
                    withJSONObject: ["choices": [["delta": ["content": piece]]]])
                return Data("data: \(String(decoding: json, as: UTF8.self))\n\n".utf8)
            } + [Data("data: [DONE]\n\n".utf8)]
    }
}

private final class RoutedProtocol: URLProtocol, @unchecked Sendable {
    // @unchecked: URLProtocol is not Sendable; the registry is guarded by `lock`.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var registry: [String: RoutedStub] = [:]

    static func register(_ stub: RoutedStub) { lock.withLock { registry[stub.host] = stub } }
    static func unregister(_ host: String) { lock.withLock { registry[host] = nil } }
    private static func stub(for request: URLRequest) -> RoutedStub? {
        guard let host = request.url?.host else { return nil }
        return lock.withLock { registry[host] }
    }

    override class func canInit(with request: URLRequest) -> Bool { stub(for: request) != nil }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let stub = Self.stub(for: request), let url = request.url else { return }
        stub.record(url.path)
        let isModels = url.path.hasSuffix("/models")
        if !isModels { stub.recordChatBody(Self.body(of: request)) }
        if let failure = isModels ? stub.modelsFailure : stub.chatFailure {
            client?.urlProtocol(self, didFailWithError: failure)
            return
        }
        let response = HTTPURLResponse(
            url: url, statusCode: isModels ? stub.modelsStatus : stub.chatStatus,
            httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if isModels {
            client?.urlProtocol(self, didLoad: stub.modelsBody)
        } else {
            for chunk in stub.chatChunks { client?.urlProtocol(self, didLoad: chunk) }
            if stub.chatHold { return }
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

private func omlxList(markItDownFirst: Bool = false) -> Data {
    let gemma = """
        {"id":"gemma-4-12B-it-qat-OptiQ-4bit","object":"model","owned_by":"omlx",\
        "model_type":"vlm","max_model_len":16384},\
        {"id":"gemma-4-12B-it-qat-OptiQ-4bit:gemma4","object":"model","owned_by":"omlx",\
        "model_type":"vlm","max_model_len":16384}
        """
    let mark = """
        {"id":"MarkItDown","object":"model","owned_by":"omlx","model_type":"markitdown",\
        "max_model_len":null}
        """
    let entries = markItDownFirst ? "\(mark),\(gemma)" : "\(gemma),\(mark)"
    return Data("{\"object\":\"list\",\"data\":[\(entries)]}".utf8)
}

private func stub(models: Data = omlxList()) -> RoutedStub {
    let stub = RoutedStub()
    stub.modelsBody = models
    return stub
}

private func collect(_ stream: AsyncThrowingStream<String, Error>) async throws -> String {
    var text = ""
    for try await piece in stream { text += piece }
    return text
}

// MARK: Model resolution

@Test(arguments: [false, true])
func autoChoiceSkipsMarkItDown(markItDownFirst: Bool) async throws {
    let engine = stub(models: omlxList(markItDownFirst: markItDownFirst)).engine()
    let model = try await engine.resolvedModel()
    #expect(model.id == "gemma-4-12B-it-qat-OptiQ-4bit")
    #expect(model.contextTokens == 16384)
}

@Test func modelListIsFetchedOnce() async throws {
    let stub = stub()
    let engine = stub.engine()
    _ = try await engine.resolvedModel()
    _ = try await engine.maxInputTokens()
    #expect(stub.requestedPaths.count == 1)
    await engine.setConfiguration(await engine.configuration)
    _ = try await engine.resolvedModel()
    #expect(stub.requestedPaths.count == 2)
}

@Test func configuredModelIsUsed() async throws {
    let engine = stub().engine(model: "gemma-4-12B-it-qat-OptiQ-4bit:gemma4")
    #expect(try await engine.resolvedModel().id == "gemma-4-12B-it-qat-OptiQ-4bit:gemma4")
}

@Test func configuredModelNotOffered() async {
    let engine = stub().engine(model: "nope")
    await #expect(
        throws: ParaphraseError.modelNotOffered(
            requested: "nope",
            offered: ["gemma-4-12B-it-qat-OptiQ-4bit", "gemma-4-12B-it-qat-OptiQ-4bit:gemma4"])
    ) { try await engine.resolvedModel() }
}

@Test func noChatModel() async {
    let stub = stub(
        models: Data(
            #"{"data":[{"id":"MarkItDown","model_type":"markitdown"}]}"#.utf8))
    await #expect(throws: ParaphraseError.noChatModel(offered: ["MarkItDown"])) {
        try await stub.engine().resolvedModel()
    }
}

@Test func missingModelsEndpointUsesTheNameAsGiven() async throws {
    let stub = stub()
    stub.modelsStatus = 404
    let model = try await stub.engine(model: "custom").resolvedModel()
    #expect(model == ServerModel(id: "custom"))
}

// MARK: Limits

@Test func maxInputTokensFromContext() async throws {
    #expect(try await stub().engine().maxInputTokens() == 5228)
    let bare = stub(models: Data(#"{"data":[{"id":"m"}]}"#.utf8))
    #expect(try await bare.engine().maxInputTokens() == 2497)
}

@Test(arguments: ["", "   ", " \n\t "])
func emptyInputNeverTouchesTheServer(text: String) async {
    let stub = stub()
    let engine = stub.engine()
    await #expect(throws: ParaphraseError.emptyInput) {
        try await collect(engine.paraphrase(text, translationLanguage: .french))
    }
    #expect(stub.requestedPaths.isEmpty)
}

@Test func tooLongInputSendsNoChatRequest() async {
    let stub = stub()
    let engine = stub.engine()
    let text = String(repeating: "word ", count: 5000)
    do {
        _ = try await collect(engine.paraphrase(text, translationLanguage: .french))
        Issue.record("expected an error")
    } catch let error as ParaphraseError {
        guard case .inputTooLong(_, let limit) = error else {
            Issue.record("wrong error \(error)")
            return
        }
        #expect(limit == 5228)
    } catch {
        Issue.record("wrong error \(error)")
    }
    #expect(stub.chatRequests == 0)
}

// MARK: Paraphrasing

@Test func streamsCleanedTextWithWhitespaceCarried() async throws {
    let stub = stub()
    stub.answer("Here is the rewrite:\n", "Could we", " move it?")
    let text = try await collect(
        stub.engine().paraphrase("  can we move it?\n", translationLanguage: .french))
    #expect(text == "  Could we move it?\n")
    #expect(stub.chatRequests == 1)
}

/// The `max_tokens` and system prompt the engine sent for `text`.
private func sentRequest(
    _ text: String, mode: ParaphraseMode, language: TranslationLanguage = .french
) async throws -> (maxTokens: Int, system: String) {
    let stub = stub()
    stub.answer("ok")
    let engine = stub.engine()
    _ = try await collect(engine.paraphrase(text, mode: mode, translationLanguage: language))
    let body = try #require(stub.chatBodies.first)
    let messages = try #require(body["messages"] as? [[String: String]])
    return (try #require(body["max_tokens"] as? Int), try #require(messages.first?["content"]))
}

@Test func translateGetsTheLargerOutputBudget() async throws {
    let text = "Please send me the quarterly report before the meeting on Friday afternoon."
    let estimate = ParaphraseEngine.estimatedTokens(for: text)
    let translate = try await sentRequest(text, mode: .translate, language: .japanese)
    #expect(translate.maxTokens == max(512, estimate * 4 + 256))
    let rephrase = try await sentRequest(text, mode: .rephrase)
    #expect(rephrase.maxTokens == max(256, estimate * 3 + 128))
    #expect(translate.maxTokens > rephrase.maxTokens)
}

@Test func translateRequestNamesTheTarget() async throws {
    let english = try await sentRequest(
        "Where is the station?", mode: .translate, language: .french)
    #expect(english.system.contains("into French"))
    let chinese = try await sentRequest(
        "你好，今天天气很好。", mode: .translate, language: .simplifiedChinese)
    #expect(chinese.system.contains("into English"))
    let taiwan = try await sentRequest(
        "Where is the station?", mode: .translate, language: .traditionalChinese)
    #expect(taiwan.system.contains("Traditional Chinese"))
}

@Test func emptyAnswerFails() async {
    let stub = stub()
    stub.answer()
    await #expect(
        throws: ParaphraseError.requestFailed(
            status: nil, message: "The model returned no text.")
    ) { try await collect(stub.engine().paraphrase("hello there", translationLanguage: .french)) }
}

@Test func unreachableChatDropsTheCachedModel() async throws {
    let stub = stub()
    let engine = stub.engine()
    _ = try await engine.resolvedModel()
    stub.chatFailure = URLError(.cannotConnectToHost)
    await #expect(throws: (any Error).self) {
        try await collect(engine.paraphrase("hello there", translationLanguage: .french))
    }
    _ = try await engine.resolvedModel()
    #expect(stub.requestedPaths.filter { $0.hasSuffix("/models") }.count == 2)
}

@Test func cancellingTheConsumerEndsPromptly() async throws {
    let stub = stub()
    stub.answer("Hello")
    stub.chatChunks.removeLast()  // no [DONE]: the connection stays open
    stub.chatHold = true
    let engine = stub.engine()
    let task = Task {
        try await collect(engine.paraphrase("hello there", translationLanguage: .french))
    }
    try await Task.sleep(for: .milliseconds(300))
    let start = ContinuousClock.now
    task.cancel()
    _ = try? await task.value
    #expect(ContinuousClock.now - start < .seconds(2))
}

// MARK: Connection

@Test func checkConnectionReady() async {
    let status = await stub().engine().checkConnection()
    guard case .ready(let model) = status else {
        Issue.record("not ready: \(status)")
        return
    }
    #expect(model.id == "gemma-4-12B-it-qat-OptiQ-4bit")
}

@Test func checkConnectionUnreachable() async {
    let stub = stub()
    stub.modelsFailure = URLError(.cannotConnectToHost)
    let status = await stub.engine().checkConnection()
    guard case .unreachable(let url, let reason) = status else {
        Issue.record("not unreachable: \(status)")
        return
    }
    #expect(url.host == stub.host)
    #expect(!reason.isEmpty)
}

@Test func checkConnectionReportsModelProblems() async {
    #expect(
        await stub().engine(model: "nope").checkConnection()
            == .modelNotOffered(
                requested: "nope",
                offered: ["gemma-4-12B-it-qat-OptiQ-4bit", "gemma-4-12B-it-qat-OptiQ-4bit:gemma4"]))
    let bare = stub(models: Data(#"{"data":[]}"#.utf8))
    #expect(await bare.engine().checkConnection() == .noChatModel(offered: []))
}

@Test func estimatedTokensIgnoresSurroundingWhitespace() {
    #expect(ParaphraseEngine.estimatedTokens(for: "  abc  ") == 1)
}

// MARK: Truncation

private func finishChunk(_ reason: String) -> Data {
    Data("data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"\(reason)\"}]}\n\n".utf8)
}

@Test func truncatedAnswerYieldsTextThenFails() async throws {
    let stub = stub()
    stub.answer("Could we", " move it?")
    stub.chatChunks.insert(finishChunk("length"), at: stub.chatChunks.count - 1)
    let engine = stub.engine()
    var text = ""
    do {
        for try await piece in engine.paraphrase(
            "  can we move it?\n", translationLanguage: .french)
        { text += piece }
        Issue.record("expected an error")
    } catch {
        #expect(error as? ParaphraseError == .outputTruncated)
    }
    #expect(text == "  Could we move it?\n")
    _ = try await engine.resolvedModel()
    #expect(stub.requestedPaths.filter { $0.hasSuffix("/models") }.count == 1)
}

@Test func stoppedAnswerFinishesNormally() async throws {
    let stub = stub()
    stub.answer("Could we", " move it?")
    stub.chatChunks.insert(finishChunk("stop"), at: stub.chatChunks.count - 1)
    let text = try await collect(
        stub.engine().paraphrase("  can we move it?\n", translationLanguage: .french))
    #expect(text == "  Could we move it?\n")
}

@Test func aLongCustomInstructionLowersTheInputLimit() async throws {
    let stub = stub()
    let instruction = String(repeating: "a", count: ParaphraseMode.maxInstructionLength)
    let mode = ParaphraseMode(id: "c", name: "C", instruction: instruction, outputLanguage: .keep)
    let lowered = ParaphraseLimits.maxInputTokens(contextTokens: 16384, mode: mode)
    #expect(lowered < ParaphraseLimits.maxInputTokens(contextTokens: 16384))
    #expect(try await stub.engine().maxInputTokens(mode: mode) == lowered)
    #expect(try await stub.engine().maxInputTokens() == 5228)
    // Fits a built-in's limit, not this one's.
    let text = String(repeating: "b", count: (lowered + 20) * 3)
    let estimate = ParaphraseEngine.estimatedTokens(for: text)
    #expect(estimate <= ParaphraseLimits.maxInputTokens(contextTokens: 16384))
    let engine = stub.engine()
    await #expect(throws: ParaphraseError.inputTooLong(estimatedTokens: estimate, limit: lowered)) {
        try await collect(engine.paraphrase(text, mode: mode, translationLanguage: .french))
    }
    #expect(stub.chatRequests == 0)
}
