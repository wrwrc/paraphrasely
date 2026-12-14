import Foundation
import NaturalLanguage

/// One run of text in a word diff, with how it differs between original and revised.
public struct DiffSegment: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case unchanged, removed, inserted }

    public var kind: Kind
    public var text: String

    public init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
    }
}

/// A word-level diff of an original text against its paraphrase.
///
/// Concatenating the `unchanged` and `removed` segments in order gives the original exactly;
/// `unchanged` and `inserted` give the revised text exactly.
///
/// The alignment is a Myers O(ND) longest-common-subsequence over tokens, after trimming the common
/// prefix and suffix. Its trace needs about D² integers, so edit distance D is capped at
/// `maxEditDistance`. Past that cap the differing middle is not aligned: it is reported as one
/// `removed` and one `inserted` segment (a coarse but still correct result).
public enum WordDiff {
    /// The largest edit distance (tokens removed plus inserted) that is aligned token by token.
    static let maxEditDistance = 3000

    public static func diff(original: String, revised: String) -> [DiffSegment] {
        let a = tokenize(original)
        let b = tokenize(revised)

        // Give each distinct token an integer id so comparisons are cheap.
        var ids: [String: Int] = [:]
        func id(_ token: String) -> Int {
            if let known = ids[token] { return known }
            let new = ids.count
            ids[token] = new
            return new
        }
        let ai = a.map(id)
        let bi = b.map(id)

        var ops: [Op] = []
        var prefix = 0
        while prefix < ai.count, prefix < bi.count, ai[prefix] == bi[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < ai.count - prefix, suffix < bi.count - prefix,
            ai[ai.count - 1 - suffix] == bi[bi.count - 1 - suffix]
        { suffix += 1 }

        ops.append(contentsOf: repeatElement(.keep, count: prefix))
        let midA = Array(ai[prefix..<(ai.count - suffix)])
        let midB = Array(bi[prefix..<(bi.count - suffix)])
        if let middle = myers(midA, midB, maxD: maxEditDistance) {
            ops.append(contentsOf: middle)
        } else {
            ops.append(contentsOf: repeatElement(.delete, count: midA.count))
            ops.append(contentsOf: repeatElement(.insert, count: midB.count))
        }
        ops.append(contentsOf: repeatElement(.keep, count: suffix))

        return segments(from: ops, a: a, b: b)
    }

    // MARK: Alignment

    enum Op { case keep, delete, insert }

    /// Myers' greedy shortest edit script. Returns nil when the edit distance exceeds `maxD`.
    static func myers(_ a: [Int], _ b: [Int], maxD: Int) -> [Op]? {
        let n = a.count
        let m = b.count
        if n == 0 { return Array(repeating: .insert, count: m) }
        if m == 0 { return Array(repeating: .delete, count: n) }
        let limit = min(n + m, maxD)
        let offset = limit + 1
        var v = [Int](repeating: 0, count: 2 * limit + 3)
        var trace: [[Int]] = []
        var found = -1
        search: for d in 0...limit {
            for k in stride(from: -d, through: d, by: 2) {
                var x: Int
                if k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1]) {
                    x = v[offset + k + 1]
                } else {
                    x = v[offset + k - 1] + 1
                }
                var y = x - k
                while x < n, y < m, a[x] == b[y] {
                    x += 1
                    y += 1
                }
                v[offset + k] = x
                if x >= n, y >= m {
                    trace.append(Array(v[(offset - d)...(offset + d)]))
                    found = d
                    break search
                }
            }
            trace.append(Array(v[(offset - d)...(offset + d)]))
        }
        if found < 0 { return nil }

        var ops: [Op] = []
        var x = n
        var y = m
        var d = found
        while d > 0 {
            let prev = trace[d - 1]  // index k + (d - 1)
            let k = x - y
            let down = k == -d || (k != d && prev[k - 1 + d - 1] < prev[k + 1 + d - 1])
            let prevK = down ? k + 1 : k - 1
            let prevX = prev[prevK + d - 1]
            let prevY = prevX - prevK
            while x > prevX, y > prevY {
                ops.append(.keep)
                x -= 1
                y -= 1
            }
            ops.append(down ? .insert : .delete)
            x = prevX
            y = prevY
            d -= 1
        }
        while x > 0, y > 0 {
            ops.append(.keep)
            x -= 1
            y -= 1
        }
        ops.reverse()
        return ops
    }

    // MARK: Segments

    private enum Block {
        case same(String)
        case change(removed: String, inserted: String)
    }

    private static func segments(from ops: [Op], a: [String], b: [String]) -> [DiffSegment] {
        var blocks: [Block] = []
        var same = ""
        var removed = ""
        var inserted = ""
        func flushChange() {
            if !removed.isEmpty || !inserted.isEmpty {
                blocks.append(.change(removed: removed, inserted: inserted))
                removed = ""
                inserted = ""
            }
        }
        func flushSame() {
            if !same.isEmpty {
                blocks.append(.same(same))
                same = ""
            }
        }
        var i = 0
        var j = 0
        for op in ops {
            switch op {
            case .keep:
                flushChange()
                same += a[i]
                i += 1
                j += 1
            case .delete:
                flushSame()
                removed += a[i]
                i += 1
            case .insert:
                flushSame()
                inserted += b[j]
                j += 1
            }
        }
        flushChange()
        flushSame()

        // Fold whitespace-only unchanged runs that sit between two changes into them.
        var folded: [Block] = []
        var index = 0
        while index < blocks.count {
            guard case .change(var rem, var ins) = blocks[index] else {
                folded.append(blocks[index])
                index += 1
                continue
            }
            index += 1
            while index + 1 < blocks.count,
                case .same(let gap) = blocks[index], gap.allSatisfy(\.isWhitespace),
                case .change(let r2, let i2) = blocks[index + 1]
            {
                rem += gap + r2
                ins += gap + i2
                index += 2
            }
            folded.append(.change(removed: rem, inserted: ins))
        }

        var result: [DiffSegment] = []
        for block in folded {
            switch block {
            case .same(let text):
                result.append(DiffSegment(kind: .unchanged, text: text))
            case .change(let rem, let ins):
                if !rem.isEmpty { result.append(DiffSegment(kind: .removed, text: rem)) }
                if !ins.isEmpty { result.append(DiffSegment(kind: .inserted, text: ins)) }
            }
        }
        return result
    }

    // MARK: Tokens

    /// Splits text into word, whitespace-run and single-punctuation tokens; Chinese and Japanese
    /// runs are split into words by `NLTokenizer`. Joining the tokens gives the text back.
    static func tokenize(_ text: String) -> [String] {
        let chars = Array(text)
        var tokens: [String] = []
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace {
                var j = i + 1
                while j < chars.count, chars[j].isWhitespace { j += 1 }
                tokens.append(String(chars[i..<j]))
                i = j
            } else if isCJK(c) {
                var j = i + 1
                while j < chars.count, isCJK(chars[j]) { j += 1 }
                tokens.append(contentsOf: cjkWords(String(chars[i..<j])))
                i = j
            } else if isWordChar(c) {
                var j = i + 1
                while j < chars.count {
                    if isWordChar(chars[j]) {
                        j += 1
                    } else if isJoiner(chars[j]), j + 1 < chars.count, isWordChar(chars[j + 1]) {
                        j += 2
                    } else {
                        break
                    }
                }
                tokens.append(String(chars[i..<j]))
                i = j
            } else {
                tokens.append(String(c))
                i += 1
            }
        }
        return tokens
    }

    private static func isJoiner(_ c: Character) -> Bool {
        c == "'" || c == "\u{2019}" || c == "-"
    }

    private static func isWordChar(_ c: Character) -> Bool {
        (c.isLetter || c.isNumber) && !isCJK(c)
    }

    private static func isCJK(_ c: Character) -> Bool {
        guard let v = c.unicodeScalars.first?.value else { return false }
        switch v {
        case 0x3040...0x30FF, 0x31F0...0x31FF, 0x3400...0x4DBF, 0x4E00...0x9FFF,
            0xF900...0xFAFF, 0x20000...0x2FFFF:
            return true
        default:
            return false
        }
    }

    /// Word tokens of a CJK run; characters the tokenizer skips become single-character tokens.
    private static func cjkWords(_ run: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = run
        var tokens: [String] = []
        var cursor = run.startIndex
        tokenizer.enumerateTokens(in: run.startIndex..<run.endIndex) { range, _ in
            if range.lowerBound < cursor { return true }
            if range.lowerBound > cursor {
                tokens.append(contentsOf: run[cursor..<range.lowerBound].map { String($0) })
            }
            tokens.append(String(run[range]))
            cursor = range.upperBound
            return true
        }
        if cursor < run.endIndex {
            tokens.append(contentsOf: run[cursor...].map { String($0) })
        }
        return tokens
    }
}
