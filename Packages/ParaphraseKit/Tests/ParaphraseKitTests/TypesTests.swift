import Foundation
import Testing

@testable import ParaphraseKit

@Test(arguments: [
    ("http://127.0.0.1:8000", true),
    ("http://127.4.5.6", true),
    ("http://localhost:1234", true),
    ("http://[::1]:8000", true),
    ("http://192.168.1.5:8000", false),
    ("https://example.com", false),
    ("http://127.0.0.1.example.com", false),
])
func loopbackDetection(url: String, expected: Bool) {
    let config = ServerConfiguration(baseURL: URL(string: url)!)
    #expect(config.isLoopback == expected)
}

@Test func maxInputTokensLeavesRoomForPromptAndOutput() {
    #expect(ParaphraseLimits.maxInputTokens(contextTokens: 8192) == 2497)
    #expect(ParaphraseLimits.maxInputTokens(contextTokens: 16384) == 5228)
    #expect(ParaphraseLimits.maxInputTokens(contextTokens: 100) == 0)
}
