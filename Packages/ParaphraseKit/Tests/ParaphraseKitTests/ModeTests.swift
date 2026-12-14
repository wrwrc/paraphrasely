import Testing

@testable import ParaphraseKit

private func mode(
    name: String = "Name", instruction: String = "Do it."
) -> ParaphraseMode {
    ParaphraseMode(id: "x", name: name, instruction: instruction, outputLanguage: .keep)
}

@Test func aValidModeHasNoProblem() {
    #expect(mode().problem == nil)
}

@Test(arguments: ["", " ", " \n\t "])
func aBlankNameIsAProblem(name: String) {
    #expect(mode(name: name).problem == .blankName)
}

@Test(arguments: ["", " ", "\n \n"])
func aBlankInstructionIsAProblem(instruction: String) {
    #expect(mode(instruction: instruction).problem == .blankInstruction)
}

@Test func nameLengthIsCountedOnTheTrimmedText() {
    let atCap = String(repeating: "a", count: ParaphraseMode.maxNameLength)
    #expect(mode(name: atCap).problem == nil)
    #expect(mode(name: "  \(atCap)\n").problem == nil)
    #expect(mode(name: atCap + "a").problem == .nameTooLong)
}

@Test func instructionLengthIsCountedOnTheTrimmedText() {
    let atCap = String(repeating: "a", count: ParaphraseMode.maxInstructionLength)
    #expect(mode(instruction: atCap).problem == nil)
    #expect(mode(instruction: "\n \(atCap) ").problem == nil)
    #expect(mode(instruction: atCap + "a").problem == .instructionTooLong)
}

@Test func theFirstProblemWins() {
    let long = String(repeating: "a", count: ParaphraseMode.maxInstructionLength + 1)
    #expect(mode(name: " ", instruction: " ").problem == .blankName)
    #expect(mode(name: " ", instruction: long).problem == .blankName)
    #expect(
        mode(name: String(repeating: "a", count: 31), instruction: " ").problem == .nameTooLong)
    #expect(mode(instruction: long).problem == .instructionTooLong)
}

// MARK: Limits

private let longInstruction = String(
    String(repeating: "Keep it plain and kind. ", count: 42)
        .prefix(ParaphraseMode.maxInstructionLength))

@Test(arguments: ParaphraseMode.builtIns)
func aBuiltInsOverheadIsTheBaseOverhead(mode: ParaphraseMode) {
    #expect(ParaphraseLimits.promptOverheadTokens(for: mode) == 700)
    #expect(
        ParaphraseLimits.maxInputTokens(contextTokens: 8192, mode: mode)
            == ParaphraseLimits.maxInputTokens(contextTokens: 8192))
}

@Test func aLongInstructionRaisesTheOverheadAndLowersTheInputLimit() {
    let long = mode(instruction: longInstruction)
    #expect(longInstruction.count == ParaphraseMode.maxInstructionLength)
    let estimate = InputPreparation.estimateTokens(longInstruction)
    #expect(estimate > ParaphraseLimits.instructionAllowanceTokens)
    #expect(
        ParaphraseLimits.promptOverheadTokens(for: long)
            == 700 + estimate - ParaphraseLimits.instructionAllowanceTokens)
    #expect(
        ParaphraseLimits.maxInputTokens(contextTokens: 8192, mode: long)
            < ParaphraseLimits.maxInputTokens(contextTokens: 8192))
    #expect(
        ParaphraseLimits.maxInputTokens(contextTokens: 8192, mode: long)
            == (8192 - ParaphraseLimits.promptOverheadTokens(for: long)) / 3)
}

@Test func theLanguageTokenIsAccountedForAtTheLongestName() {
    let token = ParaphraseMode.languageToken
    let many = String(repeating: "\(token) ", count: 100)
    let pair = ParaphraseMode(id: "p", name: "P", instruction: many, outputLanguage: .pair)
    let plain = mode(instruction: String(repeating: "x ", count: 100))
    #expect(
        ParaphraseLimits.promptOverheadTokens(for: pair)
            > ParaphraseLimits.promptOverheadTokens(for: plain))
}

@Test func outputShareFollowsTheOutputLanguage() {
    func limit(_ rule: ParaphraseMode.OutputLanguage) -> Int {
        let m = ParaphraseMode(id: "x", name: "X", instruction: "Do.", outputLanguage: rule)
        return ParaphraseLimits.maxOutputTokens(
            estimatedInputTokens: 100, contextTokens: 8192, mode: m)
    }
    #expect(limit(.keep) == 428)
    #expect(limit(.pair) == 656)
    #expect(limit(.free) == 656)
}
