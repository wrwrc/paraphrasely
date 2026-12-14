/// A deterministic SplitMix64 random number generator.
///
/// The same seed produces the same sequence on every run and machine, which is what makes a
/// failing property case reproducible from its seed alone.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    /// Creates a generator whose sequence is fully determined by `seed`.
    public init(seed: UInt64) {
        state = seed
    }

    /// The next 64 random bits.
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A uniformly distributed value in `range`, without modulo bias.
    ///
    /// Implemented here rather than with the standard library's `random(in:using:)` so the
    /// sequence cannot change with the toolchain.
    mutating func uniform(in range: ClosedRange<UInt64>) -> UInt64 {
        let span = range.upperBound - range.lowerBound
        if span == UInt64.max { return next() }
        let n = span + 1
        let threshold = (0 &- n) % n
        while true {
            let x = next()
            if x >= threshold { return range.lowerBound + x % n }
        }
    }

    /// A uniformly distributed integer in `range`.
    mutating func uniform(in range: ClosedRange<Int>) -> Int {
        let lo = UInt64(bitPattern: Int64(range.lowerBound))
        let hi = UInt64(bitPattern: Int64(range.upperBound))
        let offset = uniform(in: 0...(hi &- lo))
        return Int(Int64(bitPattern: lo &+ offset))
    }
}
