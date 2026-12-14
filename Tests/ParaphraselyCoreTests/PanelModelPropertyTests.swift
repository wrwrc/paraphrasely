import CoreGraphics
import Foundation
import ParaphraseKit
import PropertyKit
import SelectionKit
import Testing

@testable import ParaphraselyCore

/// How the fake engine fails the current stream.
enum EngineFailure: Sendable {
    case requestFailed(status: Int)
    case unreachable
    case cancelled
}

/// What the fake selection does at the next capture.
enum CaptureOutcome: Sendable {
    case selected(text: String, hasBounds: Bool)
    case failed(CaptureError)
}

/// One thing the person, the engine or the selection does to the panel.
enum PanelStep: Sendable {
    case hotkey(ownAppActive: Bool)
    case nextCapture(CaptureOutcome)
    case selectMode(ParaphraseMode)
    case tryAgain
    case paraphraseCompose
    case setComposeText(String)
    case setShowChanges(Bool)
    case toggleShowChanges
    case replace(failure: ReplaceError?)
    case copyResult
    case openSettings
    case close
    /// The engine sends a chunk on its latest stream.
    case yield(String)
    /// The engine ends its latest stream normally.
    case finish
    /// The engine ends its latest stream the way it reports a cut-off result.
    case truncate
    case fail(EngineFailure)

    private static let text = Gen<String>.words(count: 1...4)

    private static let failure = Gen<EngineFailure>.oneOf([
        Gen<Int>.int(in: 400...599).map { EngineFailure.requestFailed(status: $0) },
        .constant(.unreachable), .constant(.cancelled),
    ])

    private static let single: Gen<PanelStep> = {
        let anyText = Gen<String>.frequency([
            (3, text), (1, .constant("")), (1, .constant("  \n")),
        ])
        let captureError = Gen<CaptureError>.element(of: [
            .notTrusted, .noFocusedElement, .nothingSelected, .secureField, .secureInputActive,
        ])
        let outcome = Gen<CaptureOutcome>.frequency([
            (4, zip(text, .bool).map { CaptureOutcome.selected(text: $0, hasBounds: $1) }),
            (1, captureError.map { CaptureOutcome.failed($0) }),
        ])
        let replaceError = Gen<ReplaceError>.element(of: [
            .notTrusted, .sourceAppGone, .sourceAppNotFrontmost, .secureField,
            .secureInputActive, .pasteFailed,
        ])
        return Gen<PanelStep>.frequency([
            (6, Gen<Bool>.bool.map { PanelStep.hotkey(ownAppActive: $0) }),
            (2, outcome.map { PanelStep.nextCapture($0) }),
            (2, Gen<ParaphraseMode>.element(of: ParaphraseMode.builtIns).map { .selectMode($0) }),
            (2, .constant(.tryAgain)),
            (2, .constant(.paraphraseCompose)),
            (2, anyText.map { .setComposeText($0) }),
            (1, Gen<Bool>.bool.map { .setShowChanges($0) }),
            (1, .constant(.toggleShowChanges)),
            (8, replaceError.optional.map { .replace(failure: $0) }),
            (2, .constant(.copyResult)),
            (1, .constant(.openSettings)),
            (2, .constant(.close)),
            (8, text.map { .yield($0) }),
            (6, .constant(.finish)),
            (3, .constant(.truncate)),
            (4, failure.map { .fail($0) }),
        ])
    }()

    /// Steps that go together: the engine usually sends text before it ends or fails a stream.
    private static let group: Gen<[PanelStep]> = .frequency([
        (8, single.map { [$0] }),
        (3, zip(text, .constant(PanelStep.finish)).map { [.yield($0), $1] }),
        (2, zip(text, .constant(PanelStep.truncate)).map { [.yield($0), $1] }),
        (2, zip(text, failure).map { [.yield($0), .fail($1)] }),
    ])

    /// Up to 8 groups: between 1 and 16 steps.
    static let scenario: Gen<[PanelStep]> = group.array(count: 1...8).map { $0.flatMap { $0 } }
}

@MainActor
struct PanelModelPropertyTests {
    /// For any sequence of up to 16 steps (hotkey, mode changes, compose, replace, copy, close,
    /// every capture outcome, and the fake engine yielding, finishing, cutting off or failing its
    /// latest stream), checked after every step:
    ///
    /// - `canReplace` implies there is a capture, the phase is `.done` (so the result is
    ///   complete) and the result is not empty;
    /// - when the latest stream was ended by a cut-off, `canReplace` is false, however the
    ///   panel got there;
    /// - `canCopy` implies a non-empty result in phase `.done` or `.truncated`;
    /// - `diffSegments` is non-nil only when changes can be shown (never in Translate), are on and
    ///   the phase is `.done`;
    /// - when the engine finishes a streaming request (alone or after a last chunk) that has a
    ///   capture and a non-empty result, Replace is offered afterwards;
    /// - a Replace step writes to the selection exactly when `canReplace` held before it, and
    ///   then writes the result that was shown, to the capture that was shown;
    /// - a Replace that succeeds leaves the reset state.
    @Test func replaceIsOfferedOnlyForACompleteResultThatHasACapture() async throws {
        try await forAll(PanelStep.scenario) { steps in
            let run = ModelRun()
            defer { run.finish() }
            for step in steps {
                let before = run.model.state
                let replaceCalls = run.h.selection.replaceCalls.count
                await run.apply(step)
                let state = run.model.state

                if state.canReplace {
                    try ensure(state.capture != nil, "canReplace without a capture")
                    try ensure(state.phase == .done, "canReplace in phase \(state.phase)")
                    try ensure(!state.result.isEmpty, "canReplace with an empty result")
                }
                if let last = run.h.engine.streams.indices.last, run.truncated.contains(last) {
                    try ensure(!state.canReplace, "canReplace for a cut-off result")
                }
                if state.canCopy {
                    try ensure(
                        state.phase == .done || state.phase == .truncated,
                        "canCopy in phase \(state.phase)")
                }
                if state.diffSegments != nil {
                    try ensure(
                        state.canShowChanges && state.showChanges && state.phase == .done,
                        "diff shown too early")
                }
                if state.mode.outputLanguage == .pair {
                    try ensure(state.diffSegments == nil, "diff shown in Translate mode")
                }
                var finishes = false
                if case .finish = step { finishes = true }
                if finishes, before.phase == .streaming {
                    if state.capture != nil, !state.result.isEmpty {
                        try ensure(state.canReplace, "finished result not offered: \(state)")
                    }
                }
                if case .replace(let failure) = step {
                    let calls = run.h.selection.replaceCalls
                    if before.canReplace {
                        try ensureEqual(calls.count, replaceCalls + 1, "replace calls")
                        try ensureEqual(calls.last?.text, before.result, "replaced text")
                        try ensureEqual(calls.last?.capture.text, before.capture?.text, "capture")
                        if failure == nil {
                            try ensureEqual(state, PanelState(), "state after replace")
                        }
                    } else {
                        try ensureEqual(calls.count, replaceCalls, "replace calls")
                    }
                }
            }
        }
    }

    /// For any sequence of up to 16 steps, after `close()` (the Close step, or the hotkey while
    /// the panel is shown): every stream the fake engine handed out and the test did not end
    /// itself has been cancelled, the model has no running request and no capture in progress,
    /// and the state equals a fresh `PanelState()`.
    @Test func closeLeavesNothingRunningAndTheFreshState() async throws {
        try await forAll(PanelStep.scenario) { steps in
            let run = ModelRun()
            defer { run.finish() }
            for step in steps {
                let wasVisible = run.model.state.isVisible
                let task = run.model.activeTask
                await run.apply(step)
                var closed = false
                if case .close = step { closed = true }
                if case .hotkey = step, wasVisible { closed = true }
                guard closed else { continue }

                await task?.value
                await eventually { run.allOpenStreamsCancelled }
                try ensure(run.allOpenStreamsCancelled, "a stream was left running")
                try ensure(run.model.activeTask == nil, "the model still has a request")
                try ensureEqual(run.model.state, PanelState(), "state after close")
            }
        }
    }

    /// For any sequence of up to 16 steps, an engine event (a chunk, finish, cut-off or failure)
    /// that arrives when the model has no streaming request, such as after close or after the
    /// request was superseded, leaves the state exactly as it was; and one that arrives while it
    /// is streaming has its effect: a chunk is appended to the result, finish gives `.done`, a
    /// cut-off gives `.truncated` and keeps the result, a failure other than a cancellation
    /// gives `.failed` with no result.
    @Test func engineEventsActOnlyOnTheStreamingRequest() async throws {
        try await forAll(PanelStep.scenario) { steps in
            let run = ModelRun()
            defer { run.finish() }
            for step in steps {
                let before = run.model.state
                await run.apply(step)
                let state = run.model.state
                guard run.engineEventTargetExists(step) else { continue }
                if before.phase != .streaming {
                    try ensureEqual(state, before, "state after a stale engine event")
                    continue
                }
                switch step {
                case .yield(let chunk):
                    try ensureEqual(state.result, before.result + chunk, "result")
                    try ensureEqual(state.phase, .streaming, "phase")
                case .finish:
                    try ensureEqual(state.phase, .done, "phase")
                    try ensureEqual(state.result, before.result, "result")
                case .truncate:
                    try ensureEqual(state.phase, .truncated, "phase")
                    try ensureEqual(state.result, before.result, "result")
                case .fail(.cancelled):
                    try ensureEqual(state.phase, .idle, "phase")
                case .fail:
                    guard case .failed = state.phase else {
                        throw PropertyViolation.make("phase \(state.phase) after a failure")
                    }
                    try ensureEqual(state.result, "", "result")
                default:
                    break
                }
            }
        }
    }
}

extension PropertyViolation {
    fileprivate static func make(
        _ message: String, fileID: String = #fileID, line: Int = #line
    ) -> PropertyViolation {
        do {
            try ensure(false, message, fileID: fileID, line: line)
        } catch let violation as PropertyViolation {
            return violation
        } catch {}
        fatalError("ensure(false) did not throw")
    }
}

/// A model wired to the fakes, driven by `PanelStep`s.
@MainActor
final class ModelRun {
    let h = Harness()
    /// Indices of the streams the test ended itself (finish, cut-off or failure).
    private(set) var ended: Set<Int> = []
    /// Indices of the streams the test ended with a cut-off.
    private(set) var truncated: Set<Int> = []

    var model: PanelModel { h.model }

    var allOpenStreamsCancelled: Bool {
        h.engine.streams.enumerated().allSatisfy {
            ended.contains($0.offset) || $0.element.wasCancelled
        }
    }

    /// Whether `step` is an engine event and there is a stream for it to act on.
    func engineEventTargetExists(_ step: PanelStep) -> Bool {
        switch step {
        case .yield, .finish, .truncate, .fail: !h.engine.streams.isEmpty
        default: false
        }
    }

    /// Ends the scenario: stops whatever is still running and removes the defaults suite.
    func finish() {
        model.close()
        for stream in h.engine.streams { stream.finish() }
        h.cleanup()
    }

    func apply(_ step: PanelStep) async {
        let latest = h.engine.streams.indices.last
        switch step {
        case .hotkey(let ownApp):
            h.presenter.isOwnAppActive = ownApp
            await h.press()
        case .nextCapture(let outcome):
            switch outcome {
            case .selected(let text, let hasBounds):
                let bounds = hasBounds ? CGRect(x: 40, y: 300, width: 90, height: 18) : nil
                h.selection.captureResult = .success(makeCapture(text: text, bounds: bounds))
            case .failed(let error):
                h.selection.captureResult = .failure(error)
            }
        case .selectMode(let mode): model.selectMode(mode)
        case .tryAgain: model.tryAgain()
        case .paraphraseCompose: model.paraphraseCompose()
        case .setComposeText(let text): model.setComposeText(text)
        case .setShowChanges(let value): model.setShowChanges(value)
        case .toggleShowChanges: model.toggleShowChanges()
        case .replace(let failure):
            h.selection.replaceResult = failure.map { .failure($0) } ?? .success(.accessibility)
            await model.replace()
        case .copyResult: model.copyResult()
        case .openSettings: model.openSettings()
        case .close: model.close()
        case .yield(let chunk):
            guard let latest else { return }
            let streaming = model.state.phase == .streaming
            let expected = model.state.result + chunk
            h.engine.streams[latest].yield(chunk)
            if streaming {
                await eventually { model.state.result == expected }
            } else {
                for _ in 0..<20 { await Task.yield() }
            }
        case .finish:
            guard let latest else { return }
            end(latest) { $0.finish() }
        case .truncate:
            guard let latest else { return }
            // Only a stream still open can be cut off; a finished one ignores the event.
            if !ended.contains(latest) { truncated.insert(latest) }
            end(latest) { $0.fail(ParaphraseError.outputTruncated) }
        case .fail(let failure):
            guard let latest else { return }
            end(latest) {
                switch failure {
                case .requestFailed(let status):
                    $0.fail(ParaphraseError.requestFailed(status: status, message: "boom"))
                case .unreachable:
                    $0.fail(ParaphraseError.serverUnreachable(baseURL: URL(string: "http://x")!))
                case .cancelled:
                    $0.fail(ParaphraseError.cancelled)
                }
            }
        }
        if case .finish = step { await model.waitUntilIdle() }
        if case .truncate = step { await model.waitUntilIdle() }
        if case .fail = step { await model.waitUntilIdle() }
    }

    private func end(_ index: Int, _ how: (StreamHandle) -> Void) {
        ended.insert(index)
        how(h.engine.streams[index])
    }
}
