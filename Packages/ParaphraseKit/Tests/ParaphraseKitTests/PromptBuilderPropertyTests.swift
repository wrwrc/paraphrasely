import PropertyKit
import Testing

@testable import ParaphraseKit

/// A scenario: any text and two languages of the list.
private struct Scenario: Sendable, CustomStringConvertible {
    var text: String
    var first: TranslationLanguage
    var second: TranslationLanguage

    var description: String {
        "text: \(text.debugDescription), languages: \(first.rawValue), \(second.rawValue)"
    }
}

private let scenarios: Gen<Scenario> = Gen { g in
    let languages = Gen<TranslationLanguage>.element(of: TranslationLanguage.allCases)
    return Scenario(
        text: Gen<String>.text(length: 0...40).generate(using: &g),
        first: languages.generate(using: &g),
        second: languages.generate(using: &g))
}

/// A rewriting mode's system prompt does not depend on the translation language, and it tells
/// the model never to translate.
@Test(arguments: ParaphraseMode.allCases.filter { $0 != .translate })
func rewritingPromptIgnoresTheLanguageAndForbidsTranslating(mode: ParaphraseMode) throws {
    try forAll(scenarios) { scenario in
        let one = PromptBuilder.systemPrompt(
            for: scenario.text, mode: mode, translationLanguage: scenario.first)
        let other = PromptBuilder.systemPrompt(
            for: scenario.text, mode: mode, translationLanguage: scenario.second)
        try ensureEqual(one, other, "mode \(mode.rawValue)")
        try ensure(one.contains("Never translate"), "mode \(mode.rawValue)")
    }
}
