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

    /// Settings on `defaults` that hold exactly `modes` modes: the first of the defaults, and
    /// when more are asked for, modes of the person's own, some named at the 30-character cap.
    static func settings(_ defaults: UserDefaults, modes: Int) -> AppSettings {
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        for mode in settings.modes.dropFirst(modes) { settings.deleteMode(id: mode.id) }
        let names = [
            String(repeating: "W", count: 30), String(repeating: "漢", count: 30),
            "Make it sound like a press release", "Plain language for a customer",
            "Summarize in one sentence",
        ]
        for name in names where settings.modes.count < modes {
            let id = settings.addMode().id
            settings.updateMode(
                id: id, name: String(name.prefix(ParaphraseMode.maxNameLength)),
                instruction: "Rewrite it.", outputLanguage: .keep)
        }
        return settings
    }

    @Test(arguments: [1, 7, 12])
    func tallestHeightBoundsEveryAnchoredState(modeCount: Int) throws {
        _ = NSApplication.shared
        let suite = "PanelHeightTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = Self.settings(defaults, modes: modeCount)
        #expect(settings.modes.count == modeCount)
        let bound = PanelView.tallestHeight(for: settings.modes)
        var tallest: CGFloat = 0
        for (name, state) in Self.states() {
            let hosting = NSHostingView(
                rootView: PanelView(model: PanelModel.fixture(state: state, settings: settings)))
            hosting.layoutSubtreeIfNeeded()
            let height = hosting.fittingSize.height
            tallest = max(tallest, height)
            #expect(height <= bound, "\(name) with \(modeCount) modes is \(height) tall")
        }
        print("modes \(modeCount): bound \(bound), tallest state \(tallest)")
    }

    @Test func theSevenDefaultsKeepTheBoundAt480AndMoreChipRowsRaiseIt() throws {
        _ = NSApplication.shared
        let suite = "PanelHeightTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(PanelView.tallestHeight(for: ParaphraseMode.builtIns) == 480)
        #expect(PanelView.tallestHeight(for: Array(ParaphraseMode.builtIns.prefix(1))) == 480)
        let twelve = Self.settings(defaults, modes: 12).modes
        #expect(PanelView.tallestHeight(for: twelve) > 480)
    }
}
