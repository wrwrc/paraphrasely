import Foundation

@testable import ParaphraseKit

/// What a stubbed host answers, and what it saw. One per test, keyed by a unique host name, so
/// tests can run in parallel.
final class StubState: @unchecked Sendable {
    // @unchecked: all mutable state is guarded by `lock`.
    private let lock = NSLock()
    private var bodies: [Data] = []
    private var stopCount = 0
    private var requests: [URLRequest] = []

    let host = "stub-\(UUID().uuidString.lowercased()).test"
    var status = 200
    var chunks: [Data] = []
    var failure: URLError?
    /// Keep the connection open after the chunks, until the client stops it.
    var hold = false

    init() { StubURLProtocol.register(self) }
    deinit { StubURLProtocol.unregister(host) }

    var capturedBodies: [Data] { lock.withLock { bodies } }
    var capturedRequests: [URLRequest] { lock.withLock { requests } }
    var stopLoadingCount: Int { lock.withLock { stopCount } }

    func record(_ request: URLRequest, body: Data) {
        lock.withLock {
            bodies.append(body)
            requests.append(request)
        }
    }

    func recordStop() { lock.withLock { stopCount += 1 } }

    var client: OpenAIClient {
        OpenAIClient(baseURL: URL(string: "http://\(host)")!, session: session)
    }

    var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }

    func sse(_ text: String, splitting size: Int? = nil) {
        let data = Data(text.utf8)
        guard let size else {
            chunks = [data]
            return
        }
        chunks = stride(from: 0, to: data.count, by: size).map {
            data.subdata(in: $0..<min($0 + size, data.count))
        }
    }
}

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    // @unchecked: URLProtocol is not Sendable; `stopped` is only touched under `lock`.
    private static let registryLock = NSLock()
    nonisolated(unsafe) private static var registry: [String: StubState] = [:]

    static func register(_ state: StubState) {
        registryLock.withLock { registry[state.host] = state }
    }

    static func unregister(_ host: String) {
        registryLock.withLock { registry[host] = nil }
    }

    private static func state(for request: URLRequest) -> StubState? {
        guard let host = request.url?.host else { return nil }
        return registryLock.withLock { registry[host] }
    }

    override class func canInit(with request: URLRequest) -> Bool { state(for: request) != nil }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private var current: StubState?

    override func startLoading() {
        guard let state = Self.state(for: request), let url = request.url else { return }
        current = state
        state.record(request, body: Self.body(of: request))
        if let failure = state.failure {
            client?.urlProtocol(self, didFailWithError: failure)
            return
        }
        let response = HTTPURLResponse(
            url: url, statusCode: state.status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "text/event-stream"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for chunk in state.chunks { client?.urlProtocol(self, didLoad: chunk) }
        if !state.hold { client?.urlProtocolDidFinishLoading(self) }
    }

    override func stopLoading() { current?.recordStop() }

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
