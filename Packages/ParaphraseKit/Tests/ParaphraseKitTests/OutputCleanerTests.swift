import Testing

@testable import ParaphraseKit

private func prepared(_ text: String) -> PreparedInput {
    try! InputPreparation.prepare(text, maxInputTokens: 10_000)
}

/// Feeds `output` in deltas of `size` characters and joins everything returned.
private func streamed(_ output: String, size: Int, input: PreparedInput) -> String {
    var cleaner = StreamingOutputCleaner(input: input)
    var result = ""
    var chunk = ""
    for character in output {
        chunk.append(character)
        if chunk.count == size {
            result += cleaner.feed(chunk)
            chunk = ""
        }
    }
    if !chunk.isEmpty { result += cleaner.feed(chunk) }
    return result + cleaner.finish()
}

/// Asserts that every chunking gives `expected`.
private func expectClean(
    _ output: String, input text: String, _ expected: String,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let input = prepared(text)
    #expect(
        StreamingOutputCleaner.clean(output, input: input) == expected,
        sourceLocation: sourceLocation)
    #expect(streamed(output, size: 1, input: input) == expected, sourceLocation: sourceLocation)
    #expect(streamed(output, size: 3, input: input) == expected, sourceLocation: sourceLocation)
}

@Test func plainOutputPassesThrough() {
    expectClean("It was a fine day.", input: "The day was fine.", "It was a fine day.")
}

@Test func thinkBlockIsRemovedWhateverTheChunking() {
    expectClean("<think>let me see\nhmm</think>\n\nIt was fine.", input: "Fine.", "It was fine.")
    expectClean("<thinking>x</thinking>Result", input: "Fine.", "Result")
    expectClean("<THINK>x</THINK>Result", input: "Fine.", "Result")
}

@Test func unterminatedThinkBlockDropsEverything() {
    expectClean("<think>never closed", input: "Fine.", "")
}

@Test func strayClosingThinkTagIsDropped() {
    expectClean("</think>\nAnswer", input: "Fine.", "Answer")
}

@Test func lessThanSignsThatAreNotTagsSurvive() {
    expectClean("if a < b and <b>bold</b>", input: "x", "if a < b and <b>bold</b>")
    expectClean("a <", input: "x", "a <")
}

@Test func echoedDelimitersAreRemoved() {
    expectClean("<text>\nHello there.\n</text>", input: "Hi there.", "Hello there.")
    expectClean("Hello <text>there</text>.", input: "Hi.", "Hello there.")
}

@Test func preambleLineIsStripped() {
    expectClean("Here is the rewritten text:\n\nHello there.", input: "Hi there.", "Hello there.")
    expectClean("Sure! Here's a version:\nHello there.", input: "Hi.", "Hello there.")
    expectClean("以下是改寫後的文字：\n你好嗎", input: "你好", "你好嗎")
}

@Test func preambleIsKeptWhenInputHasAColonLine() {
    expectClean(
        "Here is the plan:\nStep one.", input: "Here is the plan:\nStep 1.",
        "Here is the plan:\nStep one.")
}

@Test func nonPreambleFirstLineIsKept() {
    expectClean("Note this:\nIt works.", input: "Check:\nit works.", "Note this:\nIt works.")
}

@Test func wrappingQuotesAreStripped() {
    expectClean("\"Hello there.\"", input: "Hi there.", "Hello there.")
    expectClean("\u{201C}Hello there.\u{201D}", input: "Hi.", "Hello there.")
    expectClean("「你好嗎」", input: "你好", "你好嗎")
    expectClean("'Hello there.'", input: "Hi.", "Hello there.")
    expectClean("『你好嗎』", input: "你好", "你好嗎")
}

@Test func quotesAreKeptWhenInputIsQuoted() {
    expectClean("\"Hello there.\"", input: "\"Hi there.\"", "\"Hello there.\"")
}

@Test func partialQuotesAreKept() {
    expectClean("\"Hello,\" she said.", input: "Hi, she said.", "\"Hello,\" she said.")
    expectClean("\"Hello there.", input: "Hi.", "Hello there.")
}

@Test func wrappingCodeFenceIsStrippedUnlessInputHasOne() {
    expectClean("```\nHello there.\n```", input: "Hi.", "Hello there.")
    expectClean("```text\nHello there.\n```\n", input: "Hi.", "Hello there.")
    expectClean("```\ncode\n```", input: "```\nx\n```", "```\ncode\n```")
}

@Test func whitespaceOfTheInputReplacesTheModels() {
    expectClean("\n  Hello there.  \n", input: "\n\nHi there.  ", "\n\nHello there.  ")
    expectClean("Hello there.", input: " Hi there. ", " Hello there. ")
    expectClean("Hello there.\n\n", input: "Hi there.\n", "Hello there.\n")
}

@Test func paragraphBreaksSurvive() {
    expectClean(
        "First paragraph.\n\nSecond paragraph.", input: "One.\n\nTwo.",
        "First paragraph.\n\nSecond paragraph.")
}

@Test func emptyOutputStaysEmpty() {
    expectClean("", input: " Hi. ", "")
    expectClean("  \n ", input: " Hi. ", "")
}

@Test func textStreamsThroughBeforeFinish() {
    var cleaner = StreamingOutputCleaner(input: prepared("Hi."))
    let first = cleaner.feed("A fairly long line of text.\nSecond line that is also long.")
    #expect(first.hasPrefix("A fairly long line of text.\nSecond line"))
    #expect(first.count > 30)
    let all = "A fairly long line of text.\nSecond line that is also long."
    #expect(first + cleaner.finish() == all)
}

@Test func longFirstLineIsDecidedAfterTheStartWindow() {
    var cleaner = StreamingOutputCleaner(input: prepared("Hi."))
    let line = String(repeating: "word ", count: 50)
    let shown = cleaner.feed(line)
    #expect(!shown.isEmpty)
}

private func shownBeforeFinish(_ output: String) -> String {
    var cleaner = StreamingOutputCleaner(input: prepared("Hi."))
    var shown = ""
    for character in output { shown += cleaner.feed(String(character)) }
    return shown
}

@Test func nonPreambleStartStreamsBeforeFinish() {
    #expect(!shownBeforeFinish("Could we move").isEmpty)
    #expect(!shownBeforeFinish("這個功能還不錯").isEmpty)
}

@Test func possiblePreambleIsStillStrippedWhenStreamedByCharacter() {
    expectClean("Here is the rewrite:\nText", input: "Hi.", "Text")
}

@Test func delimitersAreKeptWhenTheInputHasThem() {
    expectClean("The <text> element.", input: "The <text> element.", "The <text> element.")
    expectClean("A </TEXT> b", input: "Close with </text>.", "A </TEXT> b")
    expectClean("The <text> element.", input: "The element.", "The  element.")
}

@Test func thinkBlocksAreKeptWhenTheInputHasThem() {
    expectClean(
        "Use <think>x y</think> tags.", input: "Use <think> tags.",
        "Use <think>x y</think> tags.")
    expectClean("Use <think>x y</think> tags.", input: "Use tags.", "Use  tags.")
}

@Test func tagFamiliesAreIndependent() {
    expectClean(
        "<think>hmm</think>The <text> element.", input: "The <text> element.",
        "The <text> element.")
    expectClean(
        "<think>hmm</think>Use <think> tags<text>.", input: "Use <think> tags.",
        "<think>hmm</think>Use <think> tags.")
}
