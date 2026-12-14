import PropertyKit
import Testing

@testable import ParaphraseKit

private func draw(_ range: ClosedRange<Int>, _ g: inout SeededGenerator) -> Int {
    Gen<Int>.int(in: range).generate(using: &g)
}

private func chance(_ outOf: Int, _ g: inout SeededGenerator) -> Bool {
    draw(0...(outOf - 1), &g) == 0
}

/// A prepared input: the selection is words with whitespace around it, sometimes quoted, fenced
/// or containing a `<text>` or `<think>` tag (which switch the cleaner's rules off).
private let preparedInputs: Gen<PreparedInput> = Gen { g in
    var core = Gen<String>.words(count: 1...8).generate(using: &g)
    switch draw(0...9, &g) {
    case 0: core = "\"" + core + "\""
    case 1: core = "\u{300C}" + core + "\u{300D}"
    case 2: core = "```\n" + core + "\n```"
    case 3: core = core + " <text> "
    case 4: core = core + " <think> "
    default: break
    }
    let whitespace = Gen<String>.string(of: .whitespace, length: 0...3)
    let text = whitespace.generate(using: &g) + core + whitespace.generate(using: &g)
    return try! InputPreparation.prepare(text, maxInputTokens: 100_000)
}

private let preambles = [
    "Here is the rewrite:", "Here's a rewritten version:", "Sure! Here is the text:",
    "Okay, here are the results:", "Certainly:", "Rewritten text:",
    "\u{4EE5}\u{4E0B}\u{662F}\u{6539}\u{5BEB}\u{FF1A}", "Here is a note", "Note this:",
]

/// A model output: optional think block, preamble line, wrapping quotes, fence or `<text>`
/// delimiters around a body of words, and arbitrary whitespace at both ends.
private let modelOutputs: Gen<String> = Gen { g in
    var body = Gen<String>.words(count: 0...10).generate(using: &g)
    if chance(8, &g) { body += "\n\n" + Gen<String>.words(count: 1...5).generate(using: &g) }
    switch draw(0...7, &g) {
    case 0: body = "\"" + body + "\""
    case 1: body = "\u{201C}" + body + "\u{201D}"
    case 2: body = "\u{300C}" + body + "\u{300D}"
    case 3: body = "```\n" + body + "\n```"
    case 4: body = "```text\n" + body + "\n```"
    case 5: body = "<text>" + body + "</text>"
    default: break
    }
    if chance(3, &g) {
        body =
            preambles[draw(0...(preambles.count - 1), &g)] + ["\n", "\n\n"][draw(0...1, &g)] + body
    }
    if chance(4, &g) {
        let tag = ["think", "thinking"][draw(0...1, &g)]
        let reasoning = Gen<String>.words(count: 0...6).generate(using: &g)
        body = "<\(tag)>" + reasoning + "</\(tag)>" + ["", "\n", "\n\n"][draw(0...2, &g)] + body
    }
    let whitespace = Gen<String>.string(of: .whitespace, length: 0...3)
    return whitespace.generate(using: &g) + body + whitespace.generate(using: &g)
}

private func cleaned(_ chunks: [String], input: PreparedInput) -> String {
    var cleaner = StreamingOutputCleaner(input: input)
    var result = ""
    for chunk in chunks { result += cleaner.feed(chunk) }
    return result + cleaner.finish()
}

private func characterChunks(_ text: String, cuts: [Int]) -> [String] {
    split(Array(text), at: cuts).map { String($0) }
}

private func scalarChunks(_ text: String, cuts: [Int]) -> [String] {
    split(Array(text.unicodeScalars), at: cuts).map { piece in
        var chunk = String.UnicodeScalarView()
        chunk.append(contentsOf: piece)
        return String(chunk)
    }
}

/// For any input and any model output, feeding the output in pieces cut at Character boundaries
/// (any number of pieces, empty ones included) and then calling `finish()` gives exactly the
/// text of `StreamingOutputCleaner.clean(output, input:)`.
@Test func cleanerResultDoesNotDependOnCharacterChunking() throws {
    let cases = zip(preparedInputs, modelOutputs).flatMap { input, output in
        Gen<[Int]>.cutPoints(count: output.count).map { (input, output, $0) }
    }
    try forAll(cases) { input, output, cuts in
        let whole = StreamingOutputCleaner.clean(output, input: input)
        try ensureEqual(
            cleaned(characterChunks(output, cuts: cuts), input: input), whole,
            "chunked at \(cuts)")
    }
}

/// The same as `cleanerResultDoesNotDependOnCharacterChunking`, with pieces cut at unicode-scalar
/// boundaries, so a delta can end inside a grapheme cluster (an emoji sequence, a letter and its
/// combining mark, a CR and its LF).
@Test func cleanerResultDoesNotDependOnScalarChunking() throws {
    let cases = zip(preparedInputs, modelOutputs).flatMap { input, output in
        Gen<[Int]>.cutPoints(count: output.unicodeScalars.count).map { (input, output, $0) }
    }
    try forAll(cases) { input, output, cuts in
        let whole = StreamingOutputCleaner.clean(output, input: input)
        try ensureEqual(
            cleaned(scalarChunks(output, cuts: cuts), input: input), whole,
            "scalar chunks at \(cuts)")
    }
}

/// For any input and any model output (fed whole): when the result is not empty it is the input's
/// leading whitespace, then a middle with no whitespace Character at either end, then the input's
/// trailing whitespace, exactly. The model's own surrounding whitespace never shows.
@Test func cleanedTextCarriesTheInputsWhitespace() throws {
    try forAll(zip(preparedInputs, modelOutputs)) { input, output in
        let result = StreamingOutputCleaner.clean(output, input: input)
        guard !result.isEmpty else { return }
        let scalars = result.unicodeScalars
        let leading = input.leadingWhitespace.unicodeScalars
        let trailing = input.trailingWhitespace.unicodeScalars
        try ensure(scalars.starts(with: leading), "does not start with the leading whitespace")
        try ensure(
            scalars.reversed().starts(with: trailing.reversed()),
            "does not end with the trailing whitespace")
        try ensure(scalars.count >= leading.count + trailing.count, "shorter than the whitespace")
        let middle = String(
            String.UnicodeScalarView(scalars.dropFirst(leading.count).dropLast(trailing.count)))
        try ensure(middle.first?.isWhitespace != true, "middle starts with whitespace")
        try ensure(middle.last?.isWhitespace != true, "middle ends with whitespace")
    }
}

/// A first line of `length` characters, `length` falling a few characters either side of the
/// start window (200 characters) or far past it.
private func longLine(_ g: inout SeededGenerator) -> String {
    let length: Int
    switch draw(0...2, &g) {
    case 0: length = draw(190...210, &g)
    case 1: length = draw(150...199, &g)
    default: length = draw(211...400, &g)
    }
    return String(String(repeating: "abc de", count: length / 6 + 1).prefix(length))
}

/// An output opening with a quote whose closer lands before or after the 200th character, or is
/// missing from the first line.
private let longQuotedOutputs: Gen<String> = Gen { g in
    let line = longLine(&g)
    let body = Gen<String>.words(count: 1...6).generate(using: &g)
    switch draw(0...3, &g) {
    case 0: return "\"" + line + "\" " + body
    case 1: return "\u{300C}" + line + "\u{300D}\n" + body
    case 2: return "\"" + line + " " + body + "\""
    default: return "\u{300C}" + line + "\n" + body + "\u{300D}"
    }
}

/// An output opening with a preamble phrase whose colon and newline land before or after the
/// 200th character.
private let longPreambleOutputs: Gen<String> = Gen { g in
    let line = longLine(&g)
    let body = Gen<String>.words(count: 1...6).generate(using: &g)
    return "Here is " + line + ":" + ["\n", "\n\n", " "][draw(0...2, &g)] + body
}

/// An output opening with a fence whose line ends before or after the 200th character.
private let longFenceOutputs: Gen<String> = Gen { g in
    let line = longLine(&g)
    let body = Gen<String>.words(count: 1...6).generate(using: &g)
    return "```" + line + "\n" + body + "\n```"
}

private func ensureChunkingIndependent(
    _ outputs: Gen<String>, name: String = #function
) throws {
    let cases = zip(preparedInputs, outputs).flatMap { input, output in
        Gen<[Int]>.cutPoints(count: output.count).map { (input, output, $0) }
    }
    // Long outputs fed one character at a time are the slowest cases here.
    try forAll(cases, cases: 40, name: name) { input, output, cuts in
        let whole = StreamingOutputCleaner.clean(output, input: input)
        try ensureEqual(
            cleaned(characterChunks(output, cuts: cuts), input: input), whole, "cuts \(cuts)")
        try ensureEqual(
            cleaned(output.map { String($0) }, input: input), whole, "one character at a time")
    }
}

/// For any input and any output opening with a quote on a first line of about 200 characters or
/// more, feeding the output in pieces (cut at any Character boundaries, or one Character at a
/// time) gives exactly the text of `StreamingOutputCleaner.clean`: whether the opener is stripped
/// does not depend on how much of the line has arrived.
@Test func quoteDecisionDoesNotDependOnChunkingAcrossTheStartWindow() throws {
    try ensureChunkingIndependent(longQuotedOutputs)
}

/// The same for an output opening with a preamble phrase: whether the first line is dropped does
/// not depend on how much of the line has arrived.
@Test func preambleDecisionDoesNotDependOnChunkingAcrossTheStartWindow() throws {
    try ensureChunkingIndependent(longPreambleOutputs)
}

/// The same for an output opening with a fence: whether the fence line is dropped does not
/// depend on how much of the line has arrived.
@Test func fenceDecisionDoesNotDependOnChunkingAcrossTheStartWindow() throws {
    try ensureChunkingIndependent(longFenceOutputs)
}

/// A selection that could be mistaken for model decoration: it opens with a quote, an
/// apostrophe, a fence, a tag or a line that reads like a preamble, closes with a matching
/// closer, fence or tag, sometimes has a first line past the start window, and sits in any
/// whitespace.
private let decoratedSelections: Gen<String> = Gen { g in
    let openers = [
        "", "", "\"", "'", "'Tis ", "\u{201C}", "\u{2018}", "\u{300C}", "\u{300E}", "```\n",
        "```text\n", "<text>", "<think>x</think>", "<THINK>", "</think>", "Here is the plan:\n",
        "Sure thing:\n", "Okay\n", "Here's a note: ", "\u{4EE5}\u{4E0B}\u{662F}\u{FF1A}\n",
    ]
    let closers = [
        "", "", "\"", "'", "\u{201D}", "\u{2019}", "\u{300D}", "\n```", "</text>", ":", "\n",
    ]
    var core = openers[draw(0...(openers.count - 1), &g)]
    if draw(0...3, &g) == 0 { core += longLine(&g) + [" ", "\n"][draw(0...1, &g)] }
    core += Gen<String>.words(count: 1...8).generate(using: &g)
    core += closers[draw(0...(closers.count - 1), &g)]
    let whitespace = Gen<String>.string(of: .whitespace, length: 0...3)
    return whitespace.generate(using: &g) + core + whitespace.generate(using: &g)
}

/// For any selection that has something other than whitespace in it, a model that changes
/// nothing gets the text back unchanged: with `input` prepared from the selection, cleaning the
/// input's own core gives exactly the selection, whole and fed in pieces cut at any Character or
/// unicode-scalar boundaries.
@Test func cleanerReturnsAnUnchangedSelectionUnchanged() throws {
    let cases = decoratedSelections.flatMap { selection in
        zip(
            Gen<[Int]>.cutPoints(count: selection.count),
            Gen<[Int]>.cutPoints(count: selection.unicodeScalars.count)
        ).map { (selection, $0, $1) }
    }
    try forAll(cases) { selection, characterCuts, scalarCuts in
        guard !selection.allSatisfy(\.isWhitespace) else { return }
        let input = try InputPreparation.prepare(selection, maxInputTokens: 100_000)
        let core = input.core
        try ensureEqual(StreamingOutputCleaner.clean(core, input: input), selection, "whole")
        try ensureEqual(
            cleaned(characterChunks(core, cuts: characterCuts), input: input), selection,
            "character cuts \(characterCuts)")
        try ensureEqual(
            cleaned(scalarChunks(core, cuts: scalarCuts), input: input), selection,
            "scalar cuts \(scalarCuts)")
    }
}
