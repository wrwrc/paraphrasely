import Dispatch
import Foundation
import PropertyKit
import Testing

@testable import ParaphraseKit

/// Runs an async body to completion from a synchronous property.
private func blocking<T: Sendable>(_ body: @escaping @Sendable () async -> T) -> T {
    let semaphore = DispatchSemaphore(value: 0)
    let box = ResultBox<T>()
    Task.detached {
        box.value = await body()
        semaphore.signal()
    }
    semaphore.wait()
    return box.value!
}

private final class ResultBox<T: Sendable>: @unchecked Sendable {
    // @unchecked: written once before the semaphore is signalled, read after it is waited on.
    nonisolated(unsafe) var value: T?
}

private func scalarPrefixes(_ text: String, cuts: [Int]) -> [String] {
    let scalars = Array(text.unicodeScalars)
    var snapshots: [String] = []
    for cut in cuts.map({ min(max($0, 0), scalars.count) }) {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars[0..<cut])
        snapshots.append(String(view))
    }
    return snapshots + [text]
}

/// Selected text with whitespace around it, and a model reply: prose or arbitrary characters,
/// sometimes wrapped in quotes, a fence or with a preamble, for the cleaner to deal with.
private struct Reply: Sendable, CustomStringConvertible {
    var selected: String
    var final: String
    var cuts: [Int]
    /// A snapshot replacing the text so far, placed before the final one; nil for none.
    var revision: String?
    var revisionAt: Int

    var description: String {
        "selected \(String(reflecting: selected)), final \(String(reflecting: final)), "
            + "cuts \(cuts), revision \(String(reflecting: revision)) at \(revisionAt)"
    }

    var snapshots: [String] {
        var snapshots = scalarPrefixes(final, cuts: cuts)
        if let revision {
            snapshots.insert(revision, at: min(revisionAt, snapshots.count - 1))
        }
        return snapshots
    }
}

private func replies(revising: Bool) -> Gen<Reply> {
    let selected = Gen<String>.words(count: 1...6).map { " " + $0 + "\n" }
    let body: Gen<String> = .oneOf([
        .words(count: 0...10),
        .text(length: 0...30),
        .words(count: 1...6).map { "\"" + $0 + "\"" },
        .words(count: 1...6).map { "```\n" + $0 + "\n```" },
        .words(count: 1...6).map { "Here is the rewrite:\n" + $0 },
    ])
    let final = zip(body, .string(of: .whitespace, length: 0...2)).map { $0 + $1 }
    let revision: Gen<String?> =
        revising ? Gen<String>.words(count: 0...6).optional : .constant(nil)
    return zip(selected, final).flatMap { selected, final in
        zip(Gen<[Int]>.cutPoints(count: final.unicodeScalars.count), revision, .int(in: 0...8))
            .map { Reply(selected: selected, final: final, cuts: $0, revision: $1, revisionAt: $2) }
    }
}

private func runEngine(_ reply: Reply) -> Collected {
    let snapshots = reply.snapshots
    let selected = reply.selected
    return blocking {
        let model = FakeOnDeviceModel()
        model.contextSize = 100_000
        model.snapshots = snapshots.map { OnDeviceSnapshot(content: $0, outputTokens: 1) }
        let engine = OnDeviceEngine(model: model, sampling: SamplingOptions())
        return await collectDeltas(
            engine.paraphrase(selected, translationLanguage: .japanese))
    }
}

private func prepared(_ selected: String) -> PreparedInput {
    try! InputPreparation.prepare(selected, maxInputTokens: .max)
}

private let noText = ParaphraseError.requestFailed(
    status: nil, message: "The model returned no text.")
private let revisedText = ParaphraseError.requestFailed(
    status: nil, message: "Apple's model revised text it had already sent. Try again.")

/// For any selection, any reply and any scalar-boundary cuts of it, turning the reply into
/// cumulative snapshots (a prefix at each cut, ending with the whole) gives exactly
/// `StreamingOutputCleaner.clean(reply, input:)`: the deltas joined are the whole cleaned text,
/// and a reply that cleans to nothing fails with "no text".
@Test func engineOutputIsTheCleanedReplyForAnyCuttingIntoSnapshots() throws {
    try forAll(replies(revising: false)) { reply in
        let expected = StreamingOutputCleaner.clean(
            reply.final, input: prepared(reply.selected))
        let result = runEngine(reply)
        if expected.isEmpty {
            try ensureEqual(result.failure, noText, "empty reply")
            try ensureEqual(result.text, "")
        } else {
            try ensureEqual(result.failure, nil, "failure")
            try ensureEqual(result.text, expected, "text")
        }
    }
}

/// The same with a replacing snapshot placed somewhere before the final one. The engine's text
/// is the cleaned final reply. It fails only when a snapshot did not extend the one before it and
/// what was already yielded is not a prefix of the cleaned final reply; then it says so.
@Test func engineOutputIsTheCleanedFinalReplyOrARevisionErrorWhenSnapshotsAreReplaced() throws {
    try forAll(replies(revising: true)) { reply in
        let expected = StreamingOutputCleaner.clean(
            reply.final, input: prepared(reply.selected))
        let result = runEngine(reply)
        let snapshots = reply.snapshots
        var replaced = false
        for index in snapshots.indices.dropFirst()
        where !snapshots[index].unicodeScalars.starts(with: snapshots[index - 1].unicodeScalars) {
            replaced = true
        }
        switch result.failure {
        case nil:
            try ensureEqual(result.text, expected, "text")
        case revisedText?:
            try ensure(replaced, "revision error although every snapshot extended the last")
            try ensure(
                !expected.unicodeScalars.starts(with: result.text.unicodeScalars),
                "revision error although \(String(reflecting: result.text)) starts the final")
        case noText?:
            try ensure(expected.isEmpty, "no text although the final reply cleans to some")
        default:
            try ensure(false, "unexpected failure \(String(describing: result.failure))")
        }
    }
}
