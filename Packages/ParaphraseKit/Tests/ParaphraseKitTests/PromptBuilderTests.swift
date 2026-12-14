import Testing

@testable import ParaphraseKit

private let english = "The quarterly report shows that revenue grew by twelve percent last year."
private let traditional = "我們今天下午在會議室討論了新產品的設計方案，大家都覺得這個想法很有趣。"
private let simplified = "我们今天下午在会议室讨论了新产品的设计方案，大家都觉得这个想法很有趣。"

@Test func everyModeHasADistinctSystemPrompt() {
    let prompts = ParaphraseMode.allCases.map {
        PromptBuilder.messages(for: english, mode: $0)[0].content
    }
    #expect(Set(prompts).count == ParaphraseMode.allCases.count)
}

@Test(arguments: ParaphraseMode.allCases)
func messagesAreSystemThenUserWithDelimitedText(mode: ParaphraseMode) {
    let messages = PromptBuilder.messages(for: "Line one.\nLine two.", mode: mode)
    #expect(messages.map(\.role) == [.system, .user])
    #expect(messages[1].content == "<text>\nLine one.\nLine two.\n</text>")
    #expect(messages[0].content.contains("<text>"))
    #expect(messages[0].content.count < 1800)
}

@Test func traditionalChineseIsNamed() {
    let system = PromptBuilder.messages(for: traditional, mode: .rephrase)[0].content
    #expect(system.contains("The text is in Traditional Chinese."))
    #expect(system.contains("Traditional Chinese characters"))
}

@Test func simplifiedChineseIsNamed() {
    let system = PromptBuilder.messages(for: simplified, mode: .rephrase)[0].content
    #expect(system.contains("The text is in Simplified Chinese."))
}

@Test func englishIsNamed() {
    let system = PromptBuilder.messages(for: english, mode: .formal)[0].content
    #expect(system.contains("The text is in English."))
}

@Test func unsureDetectionFallsBackToTheGenericRule() {
    let system = PromptBuilder.messages(for: "12345", mode: .casual)[0].content
    #expect(!system.contains("The text is in"))
    #expect(system.contains("Never translate"))
}
