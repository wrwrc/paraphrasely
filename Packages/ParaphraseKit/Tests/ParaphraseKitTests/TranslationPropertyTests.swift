import PropertyKit
import Testing

@testable import ParaphraseKit

private func draw(_ range: ClosedRange<Int>, _ g: inout SeededGenerator) -> Int {
    Gen<Int>.int(in: range).generate(using: &g)
}

/// A scenario: the text, built from pieces of every kind, and the language chosen.
private struct Scenario: Sendable, CustomStringConvertible {
    var text: String
    var language: TranslationLanguage
    var padding: String

    var description: String { "text: \(text.debugDescription), language: \(language.rawValue)" }
}

private let scenarios: Gen<Scenario> = Gen { g in
    var text = ""
    for _ in 0..<draw(0...4, &g) {
        switch draw(0...5, &g) {
        case 0: text += Gen<String>.text(length: 0...12).generate(using: &g)
        case 1: text += Gen<String>.string(of: .cjk, length: 0...12).generate(using: &g)
        case 2: text += Gen<String>.words(count: 1...6).generate(using: &g)
        case 3: text += Gen<String>.string(of: .digit, length: 1...6).generate(using: &g)
        case 4: text += Gen<String>.string(of: .punctuation, length: 1...4).generate(using: &g)
        default: text += " "
        }
    }
    let all = TranslationLanguage.allCases
    return Scenario(
        text: text, language: all[draw(0...(all.count - 1), &g)],
        padding: Gen<String>.string(of: .whitespace, length: 1...4).generate(using: &g))
}

/// For any text and any language of the list, the target is English or the chosen language.
@Test func targetIsEnglishOrTheChosenLanguage() throws {
    try forAll(scenarios) { scenario in
        let target = TranslationDirection.target(for: scenario.text, pairedWith: scenario.language)
        try ensure(
            target == .english || target == .language(scenario.language),
            "target \(target)")
    }
}

/// Simplified and Traditional Chinese chosen give the same direction for the same text.
@Test func theTwoChineseChoicesAgreeOnTheDirection() throws {
    try forAll(scenarios) { scenario in
        let simplified = TranslationDirection.target(
            for: scenario.text, pairedWith: .simplifiedChinese)
        let traditional = TranslationDirection.target(
            for: scenario.text, pairedWith: .traditionalChinese)
        try ensureEqual(
            simplified == .english, traditional == .english, "to English for one choice only")
    }
}

/// Whitespace around the text does not change the target.
@Test func whitespaceAroundTheTextDoesNotChangeTheTarget() throws {
    try forAll(scenarios) { scenario in
        let plain = TranslationDirection.target(for: scenario.text, pairedWith: scenario.language)
        let padded = TranslationDirection.target(
            for: scenario.padding + scenario.text + scenario.padding,
            pairedWith: scenario.language)
        try ensureEqual(padded, plain, "padding \(scenario.padding.debugDescription)")
    }
}

private let tagPool = [
    "en", "en-US", "EN-gb", "en_AU", "ja-JP", "JA", "ko_KR", "fr-CA", "de", "pt-BR", "pt_PT",
    "es-419", "ES", "zh", "zh-CN", "zh-TW", "zh_HK", "zh-MO", "zh-Hans", "zh-Hant-HK",
    "zh-Hans-CN", "ZH-hant-tw", "fi-FI", "fi", "sv-SE", "nb-NO", "da", "haw", "", "-", "_",
    "xx-YY-zz", "123", "zh-", "-en", "ja--JP",
]

/// For any list of tags, listed or not, the result is on the list and is never English.
@Test func preferredLanguageIsAlwaysOnTheListAndNeverEnglish() throws {
    let tagLists = Gen<String>.element(of: tagPool).array(count: 0...6)
    try forAll(tagLists) { tags in
        let result = TranslationLanguage.preferred(from: tags)
        try ensure(TranslationLanguage.allCases.contains(result), "not on the list: \(result)")
        try ensure(!result.rawValue.hasPrefix("en"), "English: \(result.rawValue)")
    }
}
