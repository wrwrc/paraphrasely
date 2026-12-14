/// A violated expectation inside a property body, thrown by `ensure` and `ensureEqual`.
public struct PropertyViolation: Error, CustomStringConvertible, Sendable {
    /// What was expected.
    public let message: String
    /// The `#fileID` of the failed check.
    public let fileID: String
    /// The line of the failed check.
    public let line: Int

    public var description: String { "\(message) (\(fileID):\(line))" }
}

/// Throws a `PropertyViolation` when `condition` is false.
///
/// Use this, not `#expect` or `#require`, inside a property body: the thrown error reaches
/// `forAll`, which reports it together with the seed.
public func ensure(
    _ condition: Bool,
    _ message: @autoclosure () -> String,
    fileID: String = #fileID,
    line: Int = #line
) throws {
    guard condition else {
        throw PropertyViolation(message: message(), fileID: fileID, line: line)
    }
}

/// Throws a `PropertyViolation` showing both values when `actual != expected`.
public func ensureEqual<T: Equatable>(
    _ actual: T,
    _ expected: T,
    _ message: @autoclosure () -> String = "",
    fileID: String = #fileID,
    line: Int = #line
) throws {
    guard actual == expected else {
        let note = message()
        let text =
            "\(note.isEmpty ? "" : note + ": ")expected \(String(reflecting: expected)), "
            + "got \(String(reflecting: actual))"
        throw PropertyViolation(message: text, fileID: fileID, line: line)
    }
}
