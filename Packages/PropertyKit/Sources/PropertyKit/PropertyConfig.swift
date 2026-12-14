/// Seed and case-count configuration for `forAll`.
public enum PropertyConfig {
    /// Cases per property when nothing overrides it.
    public static let defaultCases = 100
    /// The run seed when neither the argument nor the environment gives one.
    public static let defaultSeed: UInt64 = 0x5EED_5EED_CAFE_F00D
    /// Environment variable holding the run seed (decimal or `0x` hex).
    public static let seedVariable = "PARAPHRASELY_PROPERTY_SEED"
    /// Environment variable replacing the case count everywhere (a positive integer).
    public static let casesVariable = "PARAPHRASELY_PROPERTY_CASES"

    /// A resolved run configuration.
    public struct Resolved: Equatable, Sendable {
        public let seed: UInt64
        public let cases: Int
    }

    /// Resolves the run seed and case count.
    ///
    /// The seed is `seed` if given, else the environment seed, else `defaultSeed`. The case count
    /// is the environment value if set, else `cases`. A malformed environment value throws.
    public static func resolve(
        environment: [String: String], seed: UInt64? = nil, cases: Int = defaultCases
    ) throws -> Resolved {
        var resolvedSeed = defaultSeed
        if let seed {
            resolvedSeed = seed
        } else if let raw = environment[seedVariable] {
            guard let parsed = parseSeed(raw) else {
                throw PropertyConfigurationError(
                    variable: seedVariable, value: raw,
                    expectation: "a decimal or 0x-prefixed hexadecimal unsigned 64-bit integer")
            }
            resolvedSeed = parsed
        }
        var resolvedCases = cases
        if let raw = environment[casesVariable] {
            guard let parsed = Int(raw.trimmingWhitespace()), parsed > 0 else {
                throw PropertyConfigurationError(
                    variable: casesVariable, value: raw, expectation: "a positive integer")
            }
            resolvedCases = parsed
        }
        guard resolvedCases > 0 else {
            throw PropertyConfigurationError(
                variable: "cases", value: String(resolvedCases), expectation: "a positive integer")
        }
        return Resolved(seed: resolvedSeed, cases: resolvedCases)
    }

    /// The seed for case `index` (1-based) of a run, so a case is reproducible from the run seed.
    public static func caseSeed(runSeed: UInt64, index: Int) -> UInt64 {
        var mixer = SeededGenerator(
            seed: runSeed ^ (UInt64(truncatingIfNeeded: index) &* 0xD1B5_4A32_D192_ED03))
        _ = mixer.next()
        return mixer.next()
    }

    /// A seed as 16 uppercase hex digits with a `0x` prefix.
    public static func hex(_ seed: UInt64) -> String {
        let digits = String(seed, radix: 16, uppercase: true)
        return "0x" + String(repeating: "0", count: 16 - digits.count) + digits
    }

    static func parseSeed(_ raw: String) -> UInt64? {
        let text = raw.trimmingWhitespace()
        if text.hasPrefix("0x") || text.hasPrefix("0X") {
            return UInt64(text.dropFirst(2), radix: 16)
        }
        return UInt64(text)
    }
}

/// A malformed `PARAPHRASELY_PROPERTY_*` value or case count.
public struct PropertyConfigurationError: Error, CustomStringConvertible, Sendable {
    public let variable: String
    public let value: String
    public let expectation: String

    public var description: String {
        "Invalid property configuration: \(variable) is \(String(reflecting: value)), "
            + "expected \(expectation)."
    }
}

extension String {
    fileprivate func trimmingWhitespace() -> String {
        var s = Substring(self)
        while let f = s.first, f.isWhitespace { s.removeFirst() }
        while let l = s.last, l.isWhitespace { s.removeLast() }
        return String(s)
    }
}
