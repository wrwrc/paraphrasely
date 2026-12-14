import AppKit
import ParaphraseKit
import ParaphraselyCore
import SelectionKit
import Testing

@testable import ParaphraselyCore
@testable import ParaphraselyUI

private struct StubEngine: ParaphraseService {
    func paraphrase(
        _ text: String, mode: ParaphraseMode, translationLanguage: TranslationLanguage
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish() }
    }
    func setConfiguration(_ configuration: ServerConfiguration) async {}
    func checkConnection() async -> ConnectionStatus { .noChatModel(offered: []) }
    func chatModels() async throws(ParaphraseError) -> [ServerModel] { [] }
}

private struct StubOnDevice: OnDeviceService {
    var isSystemSupported: Bool { true }
    func availability() async -> OnDeviceAvailability { .available }
    func supports(_ language: TranslationLanguage) async -> Bool { true }
    func paraphrase(
        _ text: String, mode: ParaphraseMode, translationLanguage: TranslationLanguage
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

@MainActor private final class StubRegistrar: HotkeyRegistering {
    private(set) var hotkey: Hotkey?
    func register(_ hotkey: Hotkey, handler: @escaping @MainActor () -> Void) throws(HotkeyError) {
        self.hotkey = hotkey
    }
}

/// A controller on an unordered panel, with made-up screens.
@MainActor private struct Rig {
    /// A 1440 x 875 screen with an 80-point Dock along the bottom.
    static let visible = CGRect(x: 0, y: 80, width: 1440, height: 795)
    static let longResult = String(repeating: "The meeting has been moved to Thursday. ", count: 40)

    let controller: PanelController
    let model: PanelModel
    let defaults: UserDefaults
    private let suite: String

    init(mouse: CGPoint = CGPoint(x: 300, y: 150), modes: Int = 7) {
        _ = NSApplication.shared
        suite = "PanelControllerTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        let settings = PanelHeightTests.settings(defaults, modes: modes)
        let windows = AppWindows(
            settingsModel: SettingsModel(
                settings: settings, engine: StubEngine(), onDevice: StubOnDevice(),
                registrar: StubRegistrar()))
        let environment = PanelEnvironment(
            screens: { [Self.visible] }, mouseLocation: { mouse },
            present: { _ in }, dismiss: { _ in })
        controller = PanelController(windows: windows, environment: environment)
        model = PanelModel.fixture(
            state: PanelControllerTests.state(result: "", phase: .streaming), settings: settings)
        controller.attach(model)
    }

    func tearDown() { defaults.removePersistentDomain(forName: suite) }

    var frame: CGRect { controller.panelFrame ?? .zero }

    /// Sets the done state with a long result and lets the observation callback run.
    func grow() async throws {
        model.state = PanelControllerTests.state(result: Self.longResult, phase: .done)
        try await PanelControllerTests.settle()
    }
}

@MainActor
struct PanelControllerTests {
    private static let original =
        "The meeting have been moved to thursday because several of the team members is not "
        + "available."

    static func state(result: String, phase: PanelPhase) -> PanelState {
        var state = PanelState()
        state.isVisible = true
        state.content = .capture(
            Capture(
                text: original,
                source: SourceApp(pid: 1, bundleIdentifier: "com.apple.Notes", name: "Notes"),
                element: nil, selectedRange: nil, bounds: nil, method: .accessibility))
        state.original = original
        state.result = result
        state.phase = phase
        return state
    }

    /// Lets the observation callback's `Task` hop and any layout it triggers run.
    static func settle() async throws {
        for _ in 0..<5 { await Task.yield() }
        try await Task.sleep(for: .milliseconds(100))
    }

    @Test func panelStaysInsideTheVisibleFrameWhenItGrowsNearTheDock() async throws {
        let rig = Rig()
        defer { rig.tearDown() }
        // A selection near the Dock: the short panel fits below it, the grown one does not.
        rig.controller.showPanel(near: CGRect(x: 200, y: 250, width: 300, height: 18))
        let shown = rig.frame

        try await rig.grow()

        let grown = rig.frame
        #expect(grown.height > shown.height, "the panel should have grown: \(shown) -> \(grown)")
        #expect(
            Rig.visible.contains(grown),
            "panel \(grown) leaves the visible frame \(Rig.visible); it was \(shown) when shown")
    }

    /// A live, ordered window keeps its top-left corner when the content grows, so the window is
    /// resized before the controller looks; the controller sees a size that is already right.
    @Test func aSizeChangeTheControllerDidNotMakeIsKeptInsideTheVisibleFrame() async throws {
        let rig = Rig()
        defer { rig.tearDown() }
        rig.controller.showPanel(near: CGRect(x: 200, y: 250, width: 300, height: 18))
        let panel = try #require(rig.controller.panelWindow)
        let shown = panel.frame

        rig.model.state = Self.state(result: Rig.longResult, phase: .done)
        // Measure the grown content, then resize the way a live window does: top-left kept.
        let hosting = try #require(panel.contentView)
        hosting.layoutSubtreeIfNeeded()
        let height = hosting.fittingSize.height
        #expect(height > shown.height)
        panel.setFrame(
            CGRect(x: shown.minX, y: shown.maxY - height, width: shown.width, height: height),
            display: false)
        try await Self.settle()

        let end = rig.frame
        #expect(
            Rig.visible.contains(end),
            "panel \(end) leaves the visible frame \(Rig.visible); it was \(shown) when shown")
    }

    @Test func nearTheDockThePanelSitsAboveTheSelectionAndGrowsUpward() async throws {
        let rig = Rig()
        defer { rig.tearDown() }
        let anchor = CGRect(x: 200, y: 140, width: 300, height: 18)
        rig.controller.showPanel(near: anchor)
        let shown = rig.frame
        #expect(abs(shown.minY - (anchor.maxY + PanelPlacement.gap)) < 0.5)

        try await rig.grow()

        let grown = rig.frame
        #expect(grown.height > shown.height)
        #expect(abs(grown.minY - (anchor.maxY + PanelPlacement.gap)) < 0.5, "\(shown) -> \(grown)")
        #expect(Rig.visible.contains(grown))
    }

    /// Twelve modes wrap onto more rows: the taller panel still sits on the side of the
    /// selection that has room for it, inside the visible frame.
    @Test func aTallChipRowStillGetsTheSideOfTheSelectionThatFitsIt() async throws {
        let rig = Rig(modes: 12)
        defer { rig.tearDown() }
        // Too little room below for the panel at its tallest, so it goes above the selection.
        let anchor = CGRect(x: 200, y: 250, width: 300, height: 18)
        rig.controller.showPanel(near: anchor)
        try await rig.grow()

        #expect(Rig.visible.contains(rig.frame), "\(rig.frame)")
        #expect(rig.frame.minY >= anchor.maxY, "\(rig.frame) should sit above \(anchor)")
    }

    @Test func aDraggedPanelKeepsItsTopLeftWhenItGrows() async throws {
        let rig = Rig()
        defer { rig.tearDown() }
        rig.controller.showPanel(near: CGRect(x: 200, y: 140, width: 300, height: 18))
        let panel = try #require(rig.controller.panelWindow)
        panel.setFrameOrigin(CGPoint(x: 600, y: 500))
        let moved = rig.frame

        try await rig.grow()

        let grown = rig.frame
        #expect(grown.height > moved.height)
        #expect(abs(grown.minX - moved.minX) < 0.5 && abs(grown.maxY - moved.maxY) < 0.5)
        #expect(Rig.visible.contains(grown))
    }

    @Test func aDraggedPanelIsKeptInsideTheVisibleFrameWhenItGrows() async throws {
        let rig = Rig()
        defer { rig.tearDown() }
        rig.controller.showPanel(near: CGRect(x: 200, y: 140, width: 300, height: 18))
        let panel = try #require(rig.controller.panelWindow)
        panel.setFrameOrigin(CGPoint(x: 600, y: 200))
        let moved = rig.frame

        try await rig.grow()

        let grown = rig.frame
        #expect(grown.height > moved.height)
        #expect(abs(grown.minX - moved.minX) < 0.5)
        #expect(Rig.visible.contains(grown), "\(moved) -> \(grown)")
    }

    @Test func withoutAnAnchorThePanelGrowsDownwardFromTheMouse() async throws {
        let rig = Rig(mouse: CGPoint(x: 300, y: 600))
        defer { rig.tearDown() }
        rig.controller.showPanel(near: nil)
        let shown = rig.frame
        #expect(abs(shown.minX - (300 + PanelPlacement.mouseOffset)) < 0.5)
        #expect(abs(shown.maxY - (600 - PanelPlacement.mouseOffset)) < 0.5)

        try await rig.grow()

        let grown = rig.frame
        #expect(grown.height > shown.height)
        #expect(abs(grown.minX - shown.minX) < 0.5 && abs(grown.maxY - shown.maxY) < 0.5)
        #expect(Rig.visible.contains(grown))
    }

    @Test func withoutAnAnchorNearTheDockThePanelIsClampedInsideWhenItGrows() async throws {
        let rig = Rig(mouse: CGPoint(x: 300, y: 200))
        defer { rig.tearDown() }
        rig.controller.showPanel(near: nil)

        try await rig.grow()

        let grown = rig.frame
        #expect(Rig.visible.contains(grown), "\(grown)")
        #expect(abs(grown.minX - (300 + PanelPlacement.mouseOffset)) < 0.5)
    }

    /// The window is resized by whichever call a caller picks; none escapes the placement.
    @Test func everyWayToResizeTheWindowKeepsTheGrowthDirectionAndTheScreen() throws {
        let sizes: [(name: String, resize: (NSWindow, CGRect) -> Void)] = [
            ("setContentSize", { w, f in w.setContentSize(CGSize(width: f.width, height: 378)) }),
            (
                "setFrame(display:)",
                { w, f in
                    w.setFrame(
                        CGRect(x: f.minX, y: f.maxY - 378, width: f.width, height: 378),
                        display: false)
                }
            ),
            (
                "setFrame(display:animate:)",
                { w, f in
                    w.setFrame(
                        CGRect(x: f.minX, y: f.maxY - 378, width: f.width, height: 378),
                        display: false, animate: false)
                }
            ),
        ]
        for (name, resize) in sizes {
            let rig = Rig()
            defer { rig.tearDown() }
            let anchor = CGRect(x: 200, y: 140, width: 300, height: 18)
            rig.controller.showPanel(near: anchor)
            let panel = try #require(rig.controller.panelWindow)
            resize(panel, panel.frame)
            #expect(Rig.visible.contains(rig.frame), "\(name): \(rig.frame)")
            #expect(
                abs(rig.frame.minY - (anchor.maxY + PanelPlacement.gap)) < 0.5,
                "\(name): \(rig.frame)")
        }
    }

    /// If a live window is ever resized without passing the frame filter, `stateChanged` is the
    /// only fallback; it must not take the moved bottom edge for a drag.
    @Test func aResizeThatBypassesTheFilterStillGrowsAwayFromTheSelection() async throws {
        let rig = Rig()
        defer { rig.tearDown() }
        let anchor = CGRect(x: 200, y: 140, width: 300, height: 18)
        rig.controller.showPanel(near: anchor)
        let panel = try #require(rig.controller.panelWindow as? PanelWindow)
        let shown = panel.frame
        panel.frameFilter = nil

        rig.model.state = Self.state(result: Rig.longResult, phase: .done)
        let hosting = try #require(panel.contentView)
        hosting.layoutSubtreeIfNeeded()
        let height = hosting.fittingSize.height
        #expect(height > shown.height)
        panel.setFrame(
            CGRect(x: shown.minX, y: shown.maxY - height, width: shown.width, height: height),
            display: false)
        try await Self.settle()

        let end = rig.frame
        #expect(abs(end.minY - (anchor.maxY + PanelPlacement.gap)) < 0.5, "\(shown) -> \(end)")
        #expect(Rig.visible.contains(end), "\(end)")
    }
}
