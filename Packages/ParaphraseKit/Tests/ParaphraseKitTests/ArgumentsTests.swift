import Testing

@testable import ParaphraseCLI
@testable import ParaphraseKit

@Test func translateModeParses() throws {
    let arguments = try parseArguments(["--mode", "translate", "hello"])
    #expect(arguments.mode == .translate)
    #expect(arguments.text == "hello")
}

@Test func languageAbsentIsNil() throws {
    #expect(try parseArguments(["--mode", "translate"]).language == nil)
}

@Test(arguments: [("ja", TranslationLanguage.japanese), ("zh-Hant-TW", .traditionalChinese)])
func languageParses(tag: String, expected: TranslationLanguage) throws {
    #expect(try parseArguments(["--language", tag]).language == expected)
}

@Test func everyLanguageTagParses() throws {
    for language in TranslationLanguage.allCases {
        #expect(try parseArguments(["--language", language.rawValue]).language == language)
    }
}

@Test(arguments: ["zh-Hant", "en", "", "JA"])
func unknownLanguageListsTheValidTags(tag: String) {
    do {
        _ = try parseArguments(["--language", tag])
        Issue.record("\"\(tag)\" was accepted")
    } catch let error as UsageError {
        #expect(error.message.contains("zh-Hans"))
        #expect(error.message.contains("zh-Hant-TW"))
        #expect(error.message.contains("sv"))
    } catch {
        Issue.record("unexpected error \(error)")
    }
}

@Test func languageNeedsAValue() {
    #expect(throws: UsageError.self) { try parseArguments(["--language"]) }
}

@Test func usageNamesTranslateAndTheDefault() {
    #expect(usageText.contains("translate"))
    #expect(usageText.contains("--language <tag>"))
    #expect(usageText.contains("zh-Hant-TW"))
}
