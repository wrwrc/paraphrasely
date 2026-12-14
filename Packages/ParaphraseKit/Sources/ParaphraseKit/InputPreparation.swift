import Foundation

/// Selected text split into the part the model sees and the whitespace around it.
struct PreparedInput: Sendable, Equatable {
    /// The text without its surrounding whitespace.
    let core: String
    /// Spaces, tabs and newlines before the core, exactly as selected.
    let leadingWhitespace: String
    /// Spaces, tabs and newlines after the core, exactly as selected.
    let trailingWhitespace: String
    /// `InputPreparation.estimateTokens(core)`.
    let estimatedTokens: Int
}

enum InputPreparation {
    /// Splits `text` into leading whitespace, core and trailing whitespace.
    /// - Throws: `.emptyInput` when nothing but whitespace is left, `.inputTooLong` when the
    ///   core is estimated above `maxInputTokens`.
    static func prepare(
        _ text: String, maxInputTokens: Int
    ) throws(ParaphraseError) -> PreparedInput {
        let leading = String(text.prefix(while: \.isWhitespace))
        let rest = text.dropFirst(leading.count)
        if rest.isEmpty { throw .emptyInput }
        var trailingCount = 0
        for character in rest.reversed() {
            guard character.isWhitespace else { break }
            trailingCount += 1
        }
        let core = String(rest.dropLast(trailingCount))
        let trailing = String(rest.suffix(trailingCount))
        let estimate = estimateTokens(core)
        if estimate > maxInputTokens {
            throw .inputTooLong(estimatedTokens: estimate, limit: maxInputTokens)
        }
        return PreparedInput(
            core: core,
            leadingWhitespace: leading,
            trailingWhitespace: trailing,
            estimatedTokens: estimate
        )
    }

    /// A deterministic, deliberately high token estimate. Every CJK ideograph, kana, hangul or
    /// full-width punctuation scalar counts 1 (such scalars often cost a token or more each);
    /// every other scalar (letters, digits, spaces, symbols) counts 1/3, summed and rounded up.
    static func estimateTokens(_ text: String) -> Int {
        var wide = 0
        var other = 0
        for scalar in text.unicodeScalars {
            if isWide(scalar.value) { wide += 1 } else { other += 1 }
        }
        return wide + (other + 2) / 3
    }

    private static func isWide(_ value: UInt32) -> Bool {
        switch value {
        case 0x1100...0x11FF,  // hangul jamo
            0x2E80...0x2FDF,  // CJK radicals
            0x3000...0x303F,  // CJK symbols and punctuation
            0x3040...0x30FF,  // hiragana, katakana
            0x3130...0x318F,  // hangul compatibility jamo
            0x31F0...0x31FF,  // katakana extensions
            0x3400...0x4DBF,  // CJK extension A
            0x4E00...0x9FFF,  // CJK unified ideographs
            0xAC00...0xD7AF,  // hangul syllables
            0xF900...0xFAFF,  // CJK compatibility ideographs
            0xFF01...0xFF60,  // full-width forms
            0xFF66...0xFF9F,  // half-width katakana
            0xFFE0...0xFFE6,  // full-width signs
            0x20000...0x2FA1F:  // CJK extensions B and later, compatibility supplement
            true
        default:
            false
        }
    }
}
