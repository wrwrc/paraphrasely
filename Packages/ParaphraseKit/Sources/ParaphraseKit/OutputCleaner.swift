import Foundation

/// Stage one: removes think blocks and the prompt's `<text>` delimiters from a stream, also
/// when a tag is split across deltas.
private struct TagFilter {
    enum Piece {
        case text(String)
        /// A `</think>` with no opening tag: whatever came before it was reasoning.
        case orphanClose
    }

    private enum Kind: Equatable { case openThink, closeThink, delimiter }

    private static let allTags: [(text: String, kind: Kind)] = [
        ("<think>", .openThink), ("<thinking>", .openThink),
        ("</think>", .closeThink), ("</thinking>", .closeThink),
        ("<text>", .delimiter), ("</text>", .delimiter),
    ]
    private static let longestTag = 11

    private let tags: [(text: String, kind: Kind)]
    private var buffer = ""
    private var inThink = false

    /// A family of tags is left alone (passes through) when its flag is false.
    init(stripDelimiters: Bool, stripThink: Bool) {
        tags = Self.allTags.filter { $0.kind == .delimiter ? stripDelimiters : stripThink }
    }

    mutating func process(_ delta: String, final: Bool) -> [Piece] {
        buffer += delta
        var pieces: [Piece] = []
        var plain = ""
        while !buffer.isEmpty {
            if inThink {
                if let end = Self.closeRange(in: buffer) {
                    buffer.removeSubrange(buffer.startIndex..<end.upperBound)
                    inThink = false
                    continue
                }
                let keep = final ? 0 : Self.longestTag - 1
                if buffer.count > keep { buffer.removeFirst(buffer.count - keep) }
                break
            }
            guard let lt = buffer.firstIndex(of: "<") else {
                plain += buffer
                buffer = ""
                break
            }
            plain += buffer[..<lt]
            buffer.removeSubrange(buffer.startIndex..<lt)
            let lower = buffer.prefix(Self.longestTag).lowercased()
            if let tag = tags.first(where: { lower.hasPrefix($0.text) }) {
                buffer.removeFirst(tag.text.count)
                switch tag.kind {
                case .openThink:
                    inThink = true
                case .closeThink:
                    if !plain.isEmpty { pieces.append(.text(plain)) }
                    plain = ""
                    pieces.append(.orphanClose)
                case .delimiter:
                    break
                }
                continue
            }
            if !final && tags.contains(where: { $0.text.hasPrefix(lower) }) { break }
            plain += "<"
            buffer.removeFirst()
        }
        if final && !inThink {
            plain += buffer
            buffer = ""
        }
        if !plain.isEmpty { pieces.append(.text(plain)) }
        return pieces
    }

    private static func closeRange(in text: String) -> Range<String.Index>? {
        let ranges = ["</think>", "</thinking>"].compactMap {
            text.range(of: $0, options: .caseInsensitive)
        }
        return ranges.min { $0.lowerBound < $1.lowerBound }
    }
}

/// The second line of defence after the prompt: cleans the model's output as it streams.
/// Feed deltas, then call `finish()`; the concatenation of everything returned is the result.
struct StreamingOutputCleaner {
    private static let quotePairs: [(open: Character, close: Character)] = [
        ("\"", "\""), ("\u{201C}", "\u{201D}"), ("\u{300C}", "\u{300D}"), ("'", "'"),
        ("\u{2018}", "\u{2019}"), ("\u{300E}", "\u{300F}"),
    ]
    private static let preamblePrefixes = [
        "here is", "here's", "here\u{2019}s", "here are", "sure", "okay", "certainly",
        "rewritten", "paraphrased", "\u{4EE5}\u{4E0B}\u{662F}", "\u{9019}\u{662F}",
        "\u{8FD9}\u{662F}",
    ]
    /// How many characters the model may write before we stop waiting for a newline.
    private static let startWindow = 200

    private let input: PreparedInput
    private var filter: TagFilter
    private var streaming = false
    /// Output not yet decided on (the start of the text).
    private var head = ""
    private var preambleChecked = false
    /// Decided output not yet emitted: trailing whitespace and a possible closing marker.
    private var held = ""
    private var closer: Character?
    private var fenceActive = false
    private var emittedAny = false

    init(input: PreparedInput) {
        self.input = input
        let core = input.core.lowercased()
        filter = TagFilter(
            stripDelimiters: !core.contains("<text>") && !core.contains("</text>"),
            stripThink: !["<think>", "</think>", "<thinking>", "</thinking>"]
                .contains { core.contains($0) }
        )
    }

    /// Cleans `full` as one chunk.
    static func clean(_ full: String, input: PreparedInput) -> String {
        var cleaner = StreamingOutputCleaner(input: input)
        return cleaner.feed(full) + cleaner.finish()
    }

    /// Returns the text that is safe to show now.
    mutating func feed(_ delta: String) -> String {
        var out = ""
        for piece in filter.process(delta, final: false) { out += handle(piece) }
        return out
    }

    /// Returns the rest of the text.
    mutating func finish() -> String {
        var out = ""
        for piece in filter.process("", final: true) { out += handle(piece) }
        if !streaming { out += advanceStart(final: true) }
        var tail = Self.trimmedTrailing(held)
        held = ""
        if fenceActive && tail.hasSuffix("```") {
            tail.removeLast(3)
            tail = Self.trimmedTrailing(tail)
        } else if let closer, tail.last == closer {
            tail.removeLast()
            tail = Self.trimmedTrailing(tail)
        }
        out += emit(tail)
        if emittedAny { out += input.trailingWhitespace }
        return out
    }

    private mutating func handle(_ piece: TagFilter.Piece) -> String {
        switch piece {
        case .orphanClose:
            if !streaming {
                head = ""
                preambleChecked = false
            }
            return ""
        case .text(let text):
            if streaming { return stream(text) }
            head += text
            return advanceStart(final: false)
        }
    }

    // MARK: Start of the output

    /// Every decision about the start is a function of the first `startWindow` characters of the
    /// text and of what follows a quote's closer found there, so it is the same however the text
    /// is cut into deltas. A line counts as ended only when its newline is inside the window.
    private mutating func advanceStart(final: Bool) -> String {
        head = Self.trimmedLeading(head)
        if !preambleChecked {
            let ready =
                head.prefix(Self.startWindow).contains(where: \.isNewline)
                || head.count >= Self.startWindow || !couldBePreamble(head)
            guard final || ready else { return "" }
            preambleChecked = true
            if let newline = head.prefix(Self.startWindow).firstIndex(where: \.isNewline),
                isPreamble(head[..<newline])
            {
                head = Self.trimmedLeading(String(head[head.index(after: newline)...]))
            }
        }
        if head.isEmpty && !final { return "" }
        if !final && head.count < 3 && "```".hasPrefix(head) { return "" }
        // A fence or an opening quote is judged on the first line, so wait for it.
        let firstLineDone =
            head.prefix(Self.startWindow).contains(where: \.isNewline)
            || head.count >= Self.startWindow
        if !final && !firstLineDone
            && (head.hasPrefix("```") || Self.quotePairs.contains { $0.open == head.first })
        {
            return ""
        }

        if head.hasPrefix("```") && !input.core.contains("```") {
            if let newline = head.prefix(Self.startWindow).firstIndex(where: \.isNewline) {
                head = String(head[head.index(after: newline)...])
                fenceActive = true
            }
        } else if let first = head.first,
            let pair = Self.quotePairs.first(where: { $0.open == first }),
            !selectionStartsWithQuote
        {
            switch Self.firstLineClosing(head, pair) {
            case .quotesAPart:
                break
            case .onlyWhitespaceAfter where !final:
                // Whether this quotes the whole text or a part depends on what follows.
                return ""
            case .onlyWhitespaceAfter, .none:
                head.removeFirst()
                head = Self.trimmedLeading(head)
                closer = pair.close
            }
        }
        streaming = true
        let text = head
        head = ""
        return stream(text)
    }

    /// Whether `text` could still turn out to start with a preamble phrase.
    private func couldBePreamble(_ text: String) -> Bool {
        let lower = text.lowercased()
        return Self.preamblePrefixes.contains { $0.hasPrefix(lower) || lower.hasPrefix($0) }
    }

    private func isPreamble(_ line: Substring) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasSuffix(":") || trimmed.hasSuffix("\u{FF1A}") else { return false }
        let inputLine = input.core.prefix(while: { !$0.isNewline })
            .trimmingCharacters(in: .whitespaces)
        if inputLine.hasSuffix(":") || inputLine.hasSuffix("\u{FF1A}") { return false }
        let lower = trimmed.lowercased()
        return Self.preamblePrefixes.contains { lower.hasPrefix($0) }
    }

    /// A leading quotation mark is the model's wrapper only when the selection itself does not
    /// begin with one.
    private var selectionStartsWithQuote: Bool {
        guard let first = input.core.first else { return false }
        return Self.quotePairs.contains { $0.open == first }
    }

    private enum QuoteClosing {
        /// The quote is not closed within the first line (inside the start window): taken to wrap
        /// a text of several lines, so the opener is stripped and a closer at the very end too.
        /// Known limit: an output opening with a part quoted that way (the quote left open on its
        /// first line) loses its opener, and a closer in mid-text stays.
        case none
        /// Closed on the first line, with text after it: it quotes a part and not the whole.
        case quotesAPart
        /// Closed on the first line, with only whitespace after it so far.
        case onlyWhitespaceAfter
    }

    /// How the quote at the start of `text` is closed on its first line, looking for the closer
    /// only within the first `startWindow` characters.
    private static func firstLineClosing(
        _ text: String, _ pair: (open: Character, close: Character)
    ) -> QuoteClosing {
        var depth = 1
        let windowEnd =
            text.index(text.startIndex, offsetBy: startWindow, limitedBy: text.endIndex)
            ?? text.endIndex
        var index = text.index(after: text.startIndex)
        while index < windowEnd {
            let character = text[index]
            if character.isNewline { return .none }
            index = text.index(after: index)
            if pair.open != pair.close && character == pair.open {
                depth += 1
            } else if character == pair.close {
                depth -= 1
                if depth == 0 {
                    return text[index...].contains { !$0.isWhitespace }
                        ? .quotesAPart : .onlyWhitespaceAfter
                }
            }
        }
        return .none
    }

    // MARK: Body

    private mutating func stream(_ text: String) -> String {
        held += text
        let tailLength = fenceActive ? 3 : (closer == nil ? 0 : 1)
        let (ready, kept) = Self.splitHeld(held, tailLength: tailLength)
        held = kept
        return emit(ready)
    }

    private mutating func emit(_ text: String) -> String {
        // The model's own whitespace never shows before the first text: the input's replaces it.
        let text = emittedAny ? text : Self.trimmedLeading(text)
        guard !text.isEmpty else { return "" }
        defer { emittedAny = true }
        return emittedAny ? text : input.leadingWhitespace + text
    }

    /// Splits off a tail to keep back: the trailing whitespace, `tailLength` characters before
    /// it, and the whitespace before those.
    private static func splitHeld(_ text: String, tailLength: Int) -> (String, String) {
        let characters = Array(text)
        var cut = characters.count
        while cut > 0 && characters[cut - 1].isWhitespace { cut -= 1 }
        cut = max(0, cut - tailLength)
        while cut > 0 && characters[cut - 1].isWhitespace { cut -= 1 }
        return (String(characters[..<cut]), String(characters[cut...]))
    }

    private static func trimmedLeading(_ text: String) -> String {
        String(text.drop(while: \.isWhitespace))
    }

    private static func trimmedTrailing(_ text: String) -> String {
        var result = Substring(text)
        while let last = result.last, last.isWhitespace { result.removeLast() }
        return String(result)
    }
}
