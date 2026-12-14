extension Gen where Value == [Int] {
    /// Sorted, unique cut offsets in `0...count`: sometimes none, sometimes every offset,
    /// usually a few.
    public static func cutPoints(count: Int) -> Gen<[Int]> {
        precondition(count >= 0, "cutPoints count must not be negative")
        return Gen { g in
            switch g.uniform(in: 0...7) {
            case 0:
                return []
            case 1:
                return Array(0...count)
            default:
                let n = g.uniform(in: 1...5)
                var offsets: [Int] = []
                for _ in 0..<n { offsets.append(g.uniform(in: 0...count)) }
                return Array(Set(offsets)).sorted()
            }
        }
    }
}

/// Splits `c` at the element offsets in `cuts`, so joining the pieces gives `c` back.
///
/// `cuts` are offsets in elements (bytes for `Array(string.utf8)`, scalars for
/// `Array(string.unicodeScalars)`). They are sorted and clamped to `0...c.count`; a cut at an
/// end or a repeated cut yields an empty piece. The result has `cuts.count + 1` pieces.
public func split<C: Collection>(_ c: C, at cuts: [Int]) -> [C.SubSequence] {
    let total = c.count
    var pieces: [C.SubSequence] = []
    var start = c.startIndex
    var startOffset = 0
    for cut in cuts.map({ min(max($0, 0), total) }).sorted() {
        let end = c.index(start, offsetBy: cut - startOffset)
        pieces.append(c[start..<end])
        start = end
        startOffset = cut
    }
    pieces.append(c[start..<c.endIndex])
    return pieces
}
