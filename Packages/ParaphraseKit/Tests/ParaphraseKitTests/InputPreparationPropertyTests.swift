import PropertyKit
import Testing

@testable import ParaphraseKit

/// Mostly text with whitespace around it, one in four whitespace only (including empty), and
/// some arbitrary text.
let preparableInputs: Gen<String> = .frequency([
    (1, .string(of: .whitespace, length: 0...6)),
    (
        2,
        zip(
            .string(of: .whitespace, length: 0...4), .words(count: 1...12),
            .string(of: .whitespace, length: 0...4)
        ).map { $0 + $1 + $2 }
    ),
    (1, .text(length: 0...40)),
])

/// For any input within the token limit: the leading whitespace, the core and the trailing
/// whitespace joined are exactly the input; the core has no whitespace Character (as
/// `Character.isWhitespace`) at either end; the two whitespace parts hold only such characters;
/// `estimatedTokens` is `estimateTokens(core)`; and `prepare` throws `emptyInput` exactly when
/// the input is empty or only whitespace.
@Test func prepareSplitsOffTheWhitespaceAroundTheCore() throws {
    try forAll(preparableInputs) { input in
        let whitespaceOnly = input.allSatisfy(\.isWhitespace)
        do {
            let prepared = try InputPreparation.prepare(input, maxInputTokens: 100_000)
            try ensure(!whitespaceOnly, "whitespace-only input was accepted")
            try ensureEqual(
                prepared.leadingWhitespace + prepared.core + prepared.trailingWhitespace, input)
            try ensure(prepared.core.first?.isWhitespace == false, "core starts with whitespace")
            try ensure(prepared.core.last?.isWhitespace == false, "core ends with whitespace")
            try ensure(prepared.leadingWhitespace.allSatisfy(\.isWhitespace), "leading")
            try ensure(prepared.trailingWhitespace.allSatisfy(\.isWhitespace), "trailing")
            try ensureEqual(
                prepared.estimatedTokens, InputPreparation.estimateTokens(prepared.core))
        } catch ParaphraseError.emptyInput {
            try ensure(whitespaceOnly, "non-empty text was rejected as empty")
        }
    }
}

/// For any input that is not whitespace-only and any limit: `prepare` throws `inputTooLong` with
/// the estimate of the core and the limit exactly when that estimate is above the limit, and
/// otherwise succeeds.
@Test func prepareEnforcesTheTokenLimit() throws {
    let input = zip(preparableInputs, .int(in: 0...30))
    try forAll(input) { text, limit in
        guard !text.allSatisfy(\.isWhitespace) else { return }
        let core = String(
            text.drop(while: \.isWhitespace).reversed().drop(while: \.isWhitespace).reversed())
        let estimate = InputPreparation.estimateTokens(core)
        do {
            _ = try InputPreparation.prepare(text, maxInputTokens: limit)
            try ensure(estimate <= limit, "accepted \(estimate) tokens over a limit of \(limit)")
        } catch ParaphraseError.inputTooLong(let estimated, let reportedLimit) {
            try ensure(estimate > limit, "rejected \(estimate) tokens under a limit of \(limit)")
            try ensureEqual(estimated, estimate)
            try ensureEqual(reportedLimit, limit)
        }
    }
}

/// For any text: the estimate is 0 for the empty text and at least 1 otherwise; it is never
/// below a third of the scalar count (rounded up) and never above the scalar count; and
/// appending text never lowers it.
@Test func tokenEstimateIsBoundedAndMonotonic() throws {
    try forAll(zip(.text(length: 0...40), .text(length: 0...20))) { text, extra in
        let estimate = InputPreparation.estimateTokens(text)
        let scalars = text.unicodeScalars.count
        try ensureEqual(estimate == 0, scalars == 0, "zero only for the empty text")
        try ensure(estimate >= (scalars + 2) / 3, "\(estimate) below a third of \(scalars)")
        try ensure(estimate <= scalars, "\(estimate) above \(scalars) scalars")
        try ensure(
            InputPreparation.estimateTokens(text + extra) >= estimate, "appending lowered it")
    }
}
