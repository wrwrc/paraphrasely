import Foundation

/// A property that failed: the first failing case, with everything needed to reproduce it.
public struct PropertyFailure: Error, CustomStringConvertible, Sendable {
    public let name: String
    public let caseNumber: Int
    public let totalCases: Int
    /// The run seed (not the per-case seed).
    public let seed: UInt64
    /// `String(reflecting:)` of the input, truncated when very long.
    public let input: String
    /// The description of the error the property threw.
    public let reason: String
    public let fileID: String
    public let line: Int

    static let maxInputLength = 2000

    init(
        name: String, caseNumber: Int, totalCases: Int, seed: UInt64, input: Any, error: any Error,
        fileID: String, line: Int
    ) {
        var text = String(reflecting: input)
        if text.count > Self.maxInputLength {
            let omitted = text.count - Self.maxInputLength
            text =
                String(text.prefix(Self.maxInputLength))
                + "... [truncated, \(omitted) more characters]"
        }
        self.name = name
        self.caseNumber = caseNumber
        self.totalCases = totalCases
        self.seed = seed
        self.input = text
        self.reason = String(describing: error)
        self.fileID = fileID
        self.line = line
    }

    public var description: String {
        let hex = PropertyConfig.hex(seed)
        return """
            Property '\(name)' failed at case \(caseNumber) of \(totalCases) (seed \(hex)).
            Location: \(fileID):\(line)
            Input: \(input)
            Reason: \(reason)
            Reproduce: \(PropertyConfig.seedVariable)=\(hex) scripts/test.sh
            """
    }
}

/// Runs `property` against inputs drawn from `gen`, stopping at the first case that throws.
///
/// The run seed is `seed`, else `PARAPHRASELY_PROPERTY_SEED`, else a fixed default; case `i`
/// (1-based) draws from `SeededGenerator(seed: PropertyConfig.caseSeed(runSeed:index:))`, so a
/// case is reproducible from the seed alone. `environment` is where those variables are read
/// from; the engine's own tests pass `[:]` so they ignore the real environment.
/// `PARAPHRASELY_PROPERTY_CASES` replaces `cases`.
/// Throws `PropertyFailure` on a failing case and `PropertyConfigurationError` on a bad setting.
public func forAll<T>(
    _ gen: Gen<T>,
    cases: Int = PropertyConfig.defaultCases,
    seed: UInt64? = nil,
    name: String = #function,
    fileID: String = #fileID,
    line: Int = #line,
    environment: [String: String] = ProcessInfo.processInfo.environment,
    _ property: (T) throws -> Void
) throws {
    let config = try PropertyConfig.resolve(
        environment: environment, seed: seed, cases: cases)
    for index in 1...config.cases {
        var generator = SeededGenerator(
            seed: PropertyConfig.caseSeed(runSeed: config.seed, index: index))
        let input = gen.generate(using: &generator)
        do {
            try property(input)
        } catch {
            throw PropertyFailure(
                name: name, caseNumber: index, totalCases: config.cases, seed: config.seed,
                input: input, error: error, fileID: fileID, line: line)
        }
    }
}

/// The async form of `forAll`. It runs on the caller's actor, so a `@MainActor` test can capture
/// non-Sendable state in `property`.
public nonisolated(nonsending) func forAll<T>(
    _ gen: Gen<T>,
    cases: Int = PropertyConfig.defaultCases,
    seed: UInt64? = nil,
    name: String = #function,
    fileID: String = #fileID,
    line: Int = #line,
    environment: [String: String] = ProcessInfo.processInfo.environment,
    _ property: (T) async throws -> Void
) async throws {
    let config = try PropertyConfig.resolve(
        environment: environment, seed: seed, cases: cases)
    for index in 1...config.cases {
        var generator = SeededGenerator(
            seed: PropertyConfig.caseSeed(runSeed: config.seed, index: index))
        let input = gen.generate(using: &generator)
        do {
            try await property(input)
        } catch {
            throw PropertyFailure(
                name: name, caseNumber: index, totalCases: config.cases, seed: config.seed,
                input: input, error: error, fileID: fileID, line: line)
        }
    }
}
