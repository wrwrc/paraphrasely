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

// MARK: Custom instruction

@Test func instructionBuildsACustomKeepMode() throws {
    let arguments = try parseArguments(["--instruction", "Make it rhyme.", "hello"])
    #expect(
        arguments.mode
            == ParaphraseMode(
                id: "custom", name: "Custom", instruction: "Make it rhyme.",
                outputLanguage: .keep))
    #expect(arguments.text == "hello")
}

@Test(arguments: ParaphraseMode.OutputLanguage.allCases)
func ruleSetsTheOutputLanguage(rule: ParaphraseMode.OutputLanguage) throws {
    let arguments = try parseArguments(["--rule", rule.rawValue, "--instruction", "Do it."])
    #expect(arguments.mode.outputLanguage == rule)
    #expect(arguments.mode.instruction == "Do it.")
}

@Test func languageAndInstructionWithPairParse() throws {
    let arguments = try parseArguments(
        ["--instruction", "Into {language}.", "--rule", "pair", "--language", "ja"])
    #expect(arguments.mode.outputLanguage == .pair)
    #expect(arguments.language == .japanese)
}

@Test func instructionCannotCombineWithMode() {
    for args in [
        ["--mode", "formal", "--instruction", "x"], ["--instruction", "x", "--mode", "formal"],
    ] {
        #expect(throws: UsageError.self) { try parseArguments(args) }
    }
}

@Test(arguments: ["", "  ", "\n"])
func aBlankInstructionIsRefused(raw: String) {
    #expect(throws: UsageError.self) { try parseArguments(["--instruction", raw]) }
}

@Test func instructionLengthIsCapped() throws {
    let atCap = String(repeating: "a", count: ParaphraseMode.maxInstructionLength)
    #expect(try parseArguments(["--instruction", atCap]).mode.instruction == atCap)
    #expect(throws: UsageError.self) { try parseArguments(["--instruction", atCap + "a"]) }
}

@Test func ruleNeedsAnInstruction() {
    #expect(throws: UsageError.self) { try parseArguments(["--rule", "free"]) }
    #expect(throws: UsageError.self) {
        try parseArguments(["--mode", "formal", "--rule", "keep"])
    }
}

@Test(arguments: ["Keep", "translate", "", "pair "])
func unknownRuleListsTheThree(raw: String) {
    do {
        _ = try parseArguments(["--instruction", "x", "--rule", raw])
        Issue.record("\"\(raw)\" was accepted")
    } catch let error as UsageError {
        #expect(error.message.contains("keep, pair, free"))
    } catch {
        Issue.record("unexpected error \(error)")
    }
}

@Test func instructionAndRuleNeedValues() {
    #expect(throws: UsageError.self) { try parseArguments(["--instruction"]) }
    #expect(throws: UsageError.self) { try parseArguments(["--instruction", "x", "--rule"]) }
}

@Test func usageDescribesInstructionAndRule() {
    #expect(usageText.contains("--instruction <text>"))
    #expect(usageText.contains("--rule <rule>"))
    #expect(usageText.contains("keep (default)"))
}

// MARK: Source

@Test func sourceDefaultsToTheServer() throws {
    #expect(try parseArguments([]).source == .server)
    #expect(try parseArguments(["--source", "server"]).source == .server)
}

@Test func sourceAppleParses() throws {
    #expect(try parseArguments(["--source", "apple", "hello"]).source == .apple)
}

@Test(arguments: ["Apple", "ondevice", "", "apple "])
func unknownSourceNamesTheValidOnes(raw: String) {
    do {
        _ = try parseArguments(["--source", raw])
        Issue.record("\"\(raw)\" was accepted")
    } catch let error as UsageError {
        #expect(error.message.contains("server"))
        #expect(error.message.contains("apple"))
    } catch {
        Issue.record("unexpected error \(error)")
    }
}

@Test func sourceNeedsAValue() {
    #expect(throws: UsageError.self) { try parseArguments(["--source"]) }
}

@Test(arguments: [
    ["--base-url", "http://127.0.0.1:1"], ["--model", "m"], ["--list-models"],
])
func serverOptionsAreRefusedWithApple(option: [String]) {
    for args in [["--source", "apple"] + option, option + ["--source", "apple"]] {
        do {
            _ = try parseArguments(args)
            Issue.record("\(args) was accepted")
        } catch let error as UsageError {
            #expect(error.message == "\(option[0]) applies to --source server only.")
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }
}

@Test func serverOptionsStillWorkWithTheServerSource() throws {
    let arguments = try parseArguments(
        ["--source", "server", "--model", "m", "--base-url", "http://10.0.0.2:9"])
    #expect(arguments.model == "m")
    #expect(arguments.baseURL.absoluteString == "http://10.0.0.2:9")
}

@Test func maxOutputTokensParses() throws {
    let arguments = try parseArguments(["--source", "apple", "--max-output-tokens", "16"])
    #expect(arguments.maxOutputTokens == 16)
    #expect(try parseArguments(["--source", "apple"]).maxOutputTokens == nil)
    #expect(
        try parseArguments(["--max-output-tokens", "16", "--source", "apple"]).maxOutputTokens
            == 16)
}

@Test(arguments: ["0", "-3", "abc", "1.5", ""])
func maxOutputTokensMustBePositive(raw: String) {
    #expect(throws: UsageError.self) {
        try parseArguments(["--source", "apple", "--max-output-tokens", raw])
    }
}

@Test func maxOutputTokensNeedsTheAppleSource() {
    #expect(throws: UsageError.self) { try parseArguments(["--max-output-tokens", "16"]) }
    #expect(throws: UsageError.self) {
        try parseArguments(["--source", "server", "--max-output-tokens", "16"])
    }
}

@Test func usageDescribesTheSource() {
    #expect(usageText.contains("--source <source>"))
    #expect(usageText.contains("Apple's on-device model (macOS 27 and Apple Intelligence)"))
    #expect(usageText.split(separator: "\n").allSatisfy { $0.count <= 100 })
}
