// Alphabets and string generators for text-processing properties. All are deterministic given
// the generator state. Characters are Swift grapheme clusters, so a string built from them can
// merge neighbours into fewer Characters (for example two regional indicators); lengths below
// count the generated pieces, not necessarily `String.count`.

extension Gen where Value == Character {
    private static func chars(_ string: String) -> Gen<Character> {
        .element(of: Array(string))
    }

    /// `a-z` and `A-Z`.
    public static var asciiLetter: Gen<Character> {
        chars("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
    }

    /// `0-9`.
    public static var digit: Gen<Character> { chars("0123456789") }

    /// ASCII punctuation, CJK and fullwidth punctuation, and curly quotes.
    public static var punctuation: Gen<Character> {
        chars(
            ".,;:!?'\"-()[]{}/\\@#&*_"
                + "\u{3002}\u{3001}\u{FF0C}\u{FF01}\u{FF1F}\u{FF1B}\u{FF1A}\u{300C}\u{300D}"
                + "\u{300E}\u{300F}\u{3010}\u{3011}\u{FF08}\u{FF09}\u{2026}\u{2014}"
                + "\u{2018}\u{2019}\u{201C}\u{201D}")
    }

    /// Space, tab, newline, CRLF (one Character), no-break space, ideographic space and the
    /// line separator U+2028.
    public static var whitespace: Gen<Character> {
        .element(of: [" ", "\t", "\n", "\r\n", "\u{00A0}", "\u{3000}", "\u{2028}"])
    }

    /// Common Chinese characters.
    public static var cjk: Gen<Character> {
        chars(
            "的一是不了人我在有他这中大来上国个到说们为子和你地出道也时年得就那要下以"
                + "生会自着去之过家学对可她里后小么心多天而能好都然没日于起还发成事只作当想"
                + "看文无开手十用主行方又如前所本见经头面公同三已老从动两长知民样现分将外但"
                + "身些与高意进把法此实回二理美点月明其种声全工已"
        )
    }

    /// Emoji, including multi-scalar ones: a ZWJ family, a flag, a skin-tone modifier sequence
    /// and a keycap.
    public static var emoji: Gen<Character> {
        .element(of: [
            "😀", "🎉", "🚀", "❤️", "🌍",
            "👨\u{200D}👩\u{200D}👧\u{200D}👦",
            "🇯🇵", "🇺🇸",
            "👍🏽", "👋🏿",
            "1\u{FE0F}\u{20E3}", "#\u{FE0F}\u{20E3}",
        ])
    }

    /// An ASCII letter followed by a combining mark, as one Character.
    public static var combining: Gen<Character> {
        let marks: [Character] = ["\u{0301}", "\u{0308}", "\u{0327}", "\u{0303}", "\u{0323}"]
        return zip(asciiLetter, .element(of: marks)).map { letter, mark in
            Character(String(letter) + String(mark))
        }
    }

    /// A mix of every alphabet above, with letters the most likely.
    public static var anyText: Gen<Character> {
        .frequency([
            (50, asciiLetter),
            (15, whitespace),
            (10, punctuation),
            (8, digit),
            (8, cjk),
            (5, combining),
            (4, emoji),
        ])
    }
}

extension Gen where Value == String {
    /// A string of characters drawn from `characters`, with a piece count in `length`.
    public static func string(of characters: Gen<Character>, length: ClosedRange<Int>)
        -> Gen<String>
    {
        characters.array(count: length).map { String($0) }
    }

    /// A string of `Gen<Character>.anyText` characters.
    public static func text(length: ClosedRange<Int>) -> Gen<String> {
        string(of: .anyText, length: length)
    }

    /// Prose-like text: `count` words (ASCII, CJK, accented, numeric, emoji) separated by runs of
    /// whitespace and punctuation.
    public static func words(count: ClosedRange<Int>) -> Gen<String> {
        let word: Gen<String> = .frequency([
            (6, string(of: .asciiLetter, length: 1...10)),
            (2, string(of: .cjk, length: 1...6)),
            (1, string(of: .combining, length: 1...5)),
            (1, string(of: .digit, length: 1...6)),
            (1, string(of: .emoji, length: 1...2)),
        ])
        let separator: Gen<String> = .frequency([
            (5, string(of: .whitespace, length: 1...2)),
            (3, string(of: .punctuation, length: 1...2)),
            (
                3,
                zip(
                    string(of: .punctuation, length: 1...1),
                    string(of: .whitespace, length: 1...2)
                ).map { $0 + $1 }
            ),
        ])
        return word.array(count: count).flatMap { words in
            Gen<String> { g in
                var result = ""
                for (index, word) in words.enumerated() {
                    if index > 0 { result += separator.generate(using: &g) }
                    result += word
                }
                return result
            }
        }
    }
}
