import Foundation
import PropertyKit
import Testing

@testable import ParaphraseKit

private func seg(_ kind: DiffSegment.Kind, _ text: String) -> DiffSegment {
    DiffSegment(kind: kind, text: text)
}

private func rebuilt(_ segments: [DiffSegment], dropping dropped: DiffSegment.Kind) -> String {
    segments.filter { $0.kind != dropped }.map(\.text).joined()
}

@Test func englishChangeInTheMiddle() {
    let result = WordDiff.diff(
        original: "The quick brown fox jumps over the dog",
        revised: "The quick red fox jumps over the dog")
    #expect(
        result == [
            seg(.unchanged, "The quick "),
            seg(.removed, "brown"),
            seg(.inserted, "red"),
            seg(.unchanged, " fox jumps over the dog"),
        ])
}

@Test func punctuationChange() {
    let result = WordDiff.diff(original: "See you friday.", revised: "See you Friday!")
    #expect(
        result == [
            seg(.unchanged, "See you "),
            seg(.removed, "friday."),
            seg(.inserted, "Friday!"),
        ])
}

@Test func whitespaceOnlyGapFoldsIntoChanges() {
    let result = WordDiff.diff(original: "a b c", revised: "x y z")
    #expect(result == [seg(.removed, "a b c"), seg(.inserted, "x y z")])
}

@Test func traditionalChineseSegmentsAreWords() {
    let original = "這個功能我覺得還不錯，但是速度有點慢"
    let revised = "這個功能還算不錯，只是速度稍慢"
    let result = WordDiff.diff(original: original, revised: revised)
    #expect(rebuilt(result, dropping: .inserted) == original)
    #expect(rebuilt(result, dropping: .removed) == revised)
    #expect(result.contains { $0.kind != .unchanged })
    #expect(result.contains { $0.text.count >= 2 })
    print(result.map { "\($0.kind):\($0.text)" })
}

@Test func mixedChineseAndEnglish() {
    let original = "我們使用 Swift 開發這個應用程式"
    let revised = "我們使用 Rust 開發這個應用程式"
    let result = WordDiff.diff(original: original, revised: revised)
    #expect(
        result == [
            seg(.unchanged, "我們使用 "),
            seg(.removed, "Swift"),
            seg(.inserted, "Rust"),
            seg(.unchanged, " 開發這個應用程式"),
        ])
}

@Test func identicalTexts() {
    #expect(
        WordDiff.diff(original: "same text.", revised: "same text.")
            == [seg(.unchanged, "same text.")])
    #expect(WordDiff.diff(original: "", revised: "").isEmpty)
}

@Test func emptySides() {
    #expect(WordDiff.diff(original: "", revised: "new") == [seg(.inserted, "new")])
    #expect(WordDiff.diff(original: "old", revised: "") == [seg(.removed, "old")])
}

@Test func apostrophesAndHyphensStayInWords() {
    #expect(
        WordDiff.tokenize("don't well-known 3.5") == [
            "don't", " ", "well-known", " ", "3", ".", "5",
        ])
}

@Test(arguments: [
    ("hello world", "hello brave new world"),
    ("The cat sat on the mat.", "A cat was sitting on a mat!"),
    ("  leading and trailing  ", "leading and trailing"),
    ("line one\nline two\r\nline three", "line one\n\nline 2\nline three"),
    ("a b c d e f", "f e d c b a"),
    ("It's a well-known fact", "It is a known fact, really"),
    ("速度很快", "速度有點慢"),
    ("改善效能，提升速度。", "提升速度，改善效能。"),
    ("日本語のテキストです", "日本語の文章でした"),
    ("Mix 中文 and English 混合", "Mixed 中文 with English 混合文字"),
    ("😀 emoji 👍 test", "😀 emoji 🎉 test!"),
    ("x", "y"),
])
func concatenationInvariants(original: String, revised: String) {
    let result = WordDiff.diff(original: original, revised: revised)
    #expect(rebuilt(result, dropping: .inserted) == original)
    #expect(rebuilt(result, dropping: .removed) == revised)
    for (first, second) in zip(result, result.dropFirst()) {
        #expect(first.kind != second.kind)
    }
}

@Test func largeInputsFinishQuickly() {
    var generator = SeededGenerator(seed: 0x1A26_E1AB_5EED_0001)
    let words = (0..<5000).map { "w\($0 % 700)" }
    var edited = words
    for _ in 0..<150 { edited[Int.random(in: 0..<edited.count, using: &generator)] = "changed" }
    let original = words.joined(separator: " ")
    let revised = edited.joined(separator: " ")

    let clock = ContinuousClock()
    let elapsed = clock.measure {
        let result = WordDiff.diff(original: original, revised: revised)
        #expect(rebuilt(result, dropping: .inserted) == original)
        #expect(rebuilt(result, dropping: .removed) == revised)
    }
    #expect(elapsed < .seconds(1))
}

@Test func totallyDifferentLargeInputsFallBackCorrectly() {
    let original = (0..<5000).map { "a\($0)" }.joined(separator: " ")
    let revised = (0..<5000).map { "b\($0)" }.joined(separator: " ")
    let clock = ContinuousClock()
    let elapsed = clock.measure {
        let result = WordDiff.diff(original: original, revised: revised)
        #expect(result == [seg(.removed, original), seg(.inserted, revised)])
    }
    #expect(elapsed < .seconds(2))
}
