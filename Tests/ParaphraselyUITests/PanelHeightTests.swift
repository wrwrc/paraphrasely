import AppKit
import ParaphraseKit
import ParaphraselyCore
import SelectionKit
import SwiftUI
import Testing

@testable import ParaphraselyCore
@testable import ParaphraselyUI

@MainActor
struct PanelHeightTests {
    private static let long = String(
        repeating: "The meeting has been moved to Thursday. ", count: 60)

    private static func state(
        result: String, phase: PanelPhase, showChanges: Bool = false,
        replaceFailure: String? = nil
    ) -> PanelState {
        var state = PanelState()
        state.isVisible = true
        state.content = .capture(
            Capture(
                text: long,
                source: SourceApp(pid: 1, bundleIdentifier: "com.apple.Notes", name: "Notes"),
                element: nil, selectedRange: nil, bounds: nil, method: .accessibility))
        state.original = long
        state.result = result
        state.phase = phase
        state.showChanges = showChanges
        state.replaceFailure = replaceFailure
        state.replaceRetryable = replaceFailure != nil
        return state
    }

    private static let replaceErrors: [ReplaceError] = [
        .notTrusted, .sourceAppGone, .sourceAppNotFrontmost, .secureField, .secureInputActive,
        .pasteFailed,
    ]

    /// The anchored states that can be tallest, each with a result long enough to hit the cap.
    private static func states() -> [(name: String, state: PanelState)] {
        let appName = "A Rather Long Application Name Pro Max"
        var all: [(String, PanelState)] = [
            ("streaming", state(result: long, phase: .streaming)),
            ("done", state(result: long, phase: .done)),
            ("done, changes", state(result: long, phase: .done, showChanges: true)),
            ("truncated", state(result: long, phase: .truncated)),
        ]
        for error in replaceErrors {
            let failure = Messages.replaceFailure(error, appName: appName).message
            all.append(
                ("done, \(error)", state(result: long, phase: .done, replaceFailure: failure)))
        }
        let tooLong = Messages.issue(
            for: ParaphraseError.inputTooLong(estimatedTokens: 123_456, limit: 4096))
        all.append(("failed", state(result: "", phase: .failed(tooLong))))
        return all
    }

    @Test func tallestHeightBoundsEveryAnchoredState() throws {
        _ = NSApplication.shared
        let suite = "PanelHeightTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        for (name, state) in Self.states() {
            let hosting = NSHostingView(
                rootView: PanelView(model: PanelModel.fixture(state: state, settings: settings)))
            hosting.layoutSubtreeIfNeeded()
            let height = hosting.fittingSize.height
            #expect(height <= PanelView.tallestHeight, "\(name) is \(height) tall")
        }
    }
}
