import PropertyKit
import Testing

@testable import ParaphraseKit

private func draw(_ range: ClosedRange<Int>, _ g: inout SeededGenerator) -> Int {
    Gen<Int>.int(in: range).generate(using: &g)
}

/// An original text and a revised text: mostly an edit of the original (tokens deleted,
/// inserted, replaced or swapped), sometimes identical, sometimes unrelated, sometimes empty.
private let diffPairs: Gen<(String, String)> = Gen { g in
    let original: String
    switch draw(0...9, &g) {
    case 0: original = ""
    case 1: original = Gen<String>.text(length: 0...40).generate(using: &g)
    default: original = Gen<String>.words(count: 1...25).generate(using: &g)
    }
    let kind = draw(0...9, &g)
    if kind == 0 { return (original, Gen<String>.words(count: 0...25).generate(using: &g)) }
    if kind == 1 { return (original, original) }
    var tokens = WordDiff.tokenize(original)
    for _ in 0..<draw(1...5, &g) {
        let fresh = Gen<String>.words(count: 1...2).generate(using: &g)
        switch draw(0...3, &g) {
        case 0 where !tokens.isEmpty:
            tokens.remove(at: draw(0...(tokens.count - 1), &g))
        case 1:
            tokens.insert(fresh, at: draw(0...tokens.count, &g))
        case 2 where !tokens.isEmpty:
            tokens[draw(0...(tokens.count - 1), &g)] = fresh
        case 3 where tokens.count >= 2:
            tokens.swapAt(draw(0...(tokens.count - 1), &g), draw(0...(tokens.count - 1), &g))
        default:
            break
        }
    }
    return (original, tokens.joined())
}

/// For any original and revised text, the `unchanged` and `removed` segments joined in order are
/// exactly the original, and the `unchanged` and `inserted` segments joined are exactly the
/// revised text.
@Test func diffSegmentsRebuildBothTexts() throws {
    try forAll(diffPairs) { original, revised in
        let result = WordDiff.diff(original: original, revised: revised)
        let before = result.filter { $0.kind != .inserted }.map(\.text).joined()
        let after = result.filter { $0.kind != .removed }.map(\.text).joined()
        try ensureEqual(before, original, "unchanged + removed")
        try ensureEqual(after, revised, "unchanged + inserted")
    }
}

/// A text diffed against itself is one `unchanged` segment holding the whole text; the empty
/// text gives no segments at all.
@Test func diffOfATextWithItselfIsUnchanged() throws {
    let texts = Gen<String>.frequency([
        (1, .constant("")),
        (3, .text(length: 0...40)),
        (6, .words(count: 1...25)),
    ])
    try forAll(texts) { text in
        let result = WordDiff.diff(original: text, revised: text)
        try ensureEqual(result, text.isEmpty ? [] : [DiffSegment(kind: .unchanged, text: text)])
    }
}

/// For any original and revised text, the segments are never empty and no two adjacent segments
/// have the same kind.
@Test func diffSegmentsAreNonEmptyAndAlternate() throws {
    try forAll(diffPairs) { original, revised in
        let result = WordDiff.diff(original: original, revised: revised)
        try ensure(result.allSatisfy { !$0.text.isEmpty }, "an empty segment in \(result)")
        for (left, right) in zip(result, result.dropFirst()) {
            try ensure(left.kind != right.kind, "adjacent \(left.kind) segments in \(result)")
        }
    }
}
