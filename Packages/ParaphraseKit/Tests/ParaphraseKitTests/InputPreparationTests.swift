import Testing

@testable import ParaphraseKit

@Test(arguments: ["", " ", "\n\t \n"])
func emptyOrWhitespaceOnlyThrows(text: String) {
    #expect(throws: ParaphraseError.emptyInput) {
        try InputPreparation.prepare(text, maxInputTokens: 100)
    }
}

@Test func tooLongThrowsWithTheNumbers() {
    let text = String(repeating: "a", count: 300)
    #expect(throws: ParaphraseError.inputTooLong(estimatedTokens: 100, limit: 50)) {
        try InputPreparation.prepare(text, maxInputTokens: 50)
    }
}

@Test func atTheLimitIsAccepted() throws {
    let text = String(repeating: "a", count: 300)
    let prepared = try InputPreparation.prepare(text, maxInputTokens: 100)
    #expect(prepared.estimatedTokens == 100)
}

@Test func estimateCountsCJKOnePerScalarAndOthersOnePerThree() {
    #expect(InputPreparation.estimateTokens("你好世界") == 4)
    #expect(InputPreparation.estimateTokens("こんにちは") == 5)
    #expect(InputPreparation.estimateTokens("안녕하세요") == 5)
    #expect(InputPreparation.estimateTokens("你好，") == 3)
    #expect(InputPreparation.estimateTokens("abc") == 1)
    #expect(InputPreparation.estimateTokens("abcd") == 2)
    #expect(InputPreparation.estimateTokens("") == 0)
    #expect(InputPreparation.estimateTokens("hello 世界") == 2 + 2)
}

@Test(arguments: [
    ("\n\nHello world.", "\n\n", "Hello world.", ""),
    ("Hello world. ", "", "Hello world.", " "),
    ("  \tHello\nworld\n\n", "  \t", "Hello\nworld", "\n\n"),
    ("x", "", "x", ""),
])
func whitespaceIsCarriedExactly(text: String, leading: String, core: String, trailing: String)
    throws
{
    let prepared = try InputPreparation.prepare(text, maxInputTokens: 100)
    #expect(prepared.leadingWhitespace == leading)
    #expect(prepared.core == core)
    #expect(prepared.trailingWhitespace == trailing)
    #expect(prepared.leadingWhitespace + prepared.core + prepared.trailingWhitespace == text)
}
