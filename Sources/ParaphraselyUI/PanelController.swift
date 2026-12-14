import AppKit
import Observation
import ParaphraseKit
import ParaphraselyCore
import SwiftUI

/// What the controller asks of the screen and the window server, so a test can answer with made-up
/// rectangles and never order the panel onto the screen.
struct PanelEnvironment {
    /// The visible frames of all screens.
    var screens: @MainActor () -> [CGRect]
    var mouseLocation: @MainActor () -> CGPoint
    var present: @MainActor (NSWindow) -> Void
    var dismiss: @MainActor (NSWindow) -> Void

    static let live = PanelEnvironment(
        screens: { NSScreen.screens.map(\.visibleFrame) },
        mouseLocation: { NSEvent.mouseLocation },
        present: {
            $0.orderFrontRegardless()
            $0.makeKey()
        },
        dismiss: { $0.orderOut(nil) })
}

/// Owns the panel window and shows it where the model asks; the live `PanelPresenting`.
@MainActor
public final class PanelController: PanelPresenting {
    /// How long to keep waiting after the panel gave up key status. The synthetic ⌘V goes to
    /// whichever window is key, and the source app needs a moment to take key status back.
    static let focusSettleDelay: Duration = .milliseconds(80)

    private let windows: AppWindows
    private let environment: PanelEnvironment
    private var isShown = false
    /// Where the panel is and which way it grows; set by `showPanel`, cleared by `hidePanel`.
    private var layout: PanelLayout?
    private var panel: PanelWindow?
    private var hosting: NSHostingView<PanelView>?
    private var model: PanelModel?

    init(windows: AppWindows, environment: PanelEnvironment = .live) {
        self.windows = windows
        self.environment = environment
    }

    /// Connects the model whose state the panel shows. Call once, before the first show.
    func attach(_ model: PanelModel) {
        self.model = model
        let hosting = NSHostingView(rootView: PanelView(model: model))
        let panel = PanelWindow(model: model)
        panel.contentView = hosting
        panel.frameFilter = { [weak self] proposed, current in
            self?.filter(proposed: proposed, current: current) ?? proposed
        }
        self.hosting = hosting
        self.panel = panel
        observeState()
    }

    /// The panel's current frame, for tests.
    var panelFrame: CGRect? { panel?.frame }

    /// The panel window, for tests that resize it the way AppKit does.
    var panelWindow: NSWindow? { panel }

    // MARK: PanelPresenting

    public var isOwnAppActive: Bool { NSApp.isActive }

    public func showPanel(near anchor: CGRect?) {
        guard let panel, let hosting else { return }
        let size = fittingSize(of: hosting)
        let layout = PanelLayout(
            size: size,
            tallest: PanelView.tallestHeight(for: model?.modes ?? ParaphraseMode.builtIns),
            anchor: anchor,
            mouse: environment.mouseLocation(), screens: environment.screens())
        self.layout = layout
        panel.setFrame(layout.frame, display: false)
        isShown = true
        environment.present(panel)
        panel.invalidateShadow()
        focusComposeEditorIfNeeded()
    }

    public func hidePanel() {
        isShown = false
        layout = nil
        if let panel { environment.dismiss(panel) }
    }

    /// With a non-activating panel the source app never stopped being active; this returns once
    /// the panel has given up key status.
    public func waitForSourceFocus() async {
        for _ in 0..<15 {
            guard panel?.isKeyWindow == true else { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        try? await Task.sleep(for: Self.focusSettleDelay)
    }

    public func showOnboarding() { windows.showOnboarding() }

    public func openSettings() { windows.showSettings() }

    // MARK: Sizing

    private func fittingSize(of hosting: NSHostingView<PanelView>) -> CGSize {
        hosting.layoutSubtreeIfNeeded()
        return hosting.fittingSize
    }

    private func observeState() {
        guard let model else { return }
        withObservationTracking {
            _ = model.state
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.stateChanged()
                self?.observeState()
            }
        }
    }

    /// Brings the panel to the frame its layout gives for the content's size, whatever resized
    /// the window first: it grows away from the anchor (or downward from its top-left corner
    /// when there is none or it was dragged) and stays inside the visible frame, also when the
    /// window already has the right size.
    private func stateChanged() {
        guard let panel, let hosting, isShown, var layout else { return }
        let target = layout.resize(
            to: fittingSize(of: hosting), current: panel.frame, screens: environment.screens())
        self.layout = layout
        guard !Self.sameFrame(target, panel.frame) else { return }
        panel.setFrame(target, display: true)
        panel.invalidateShadow()
    }

    /// Every size change of the window passes through here, whoever makes it (the hosting view
    /// resizing its window as the content grows, or the controller itself).
    private func filter(proposed: CGRect, current: CGRect) -> CGRect {
        guard isShown, var layout else { return proposed }
        // The controller's own placement, or a move (a drag, which `resize` detects later).
        if Self.sameFrame(proposed, layout.frame) || Self.sameSize(proposed, current) {
            return proposed
        }
        let frame = layout.resize(
            to: proposed.size, current: current, screens: environment.screens())
        self.layout = layout
        return frame
    }

    private static func sameSize(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.width - b.width) <= 0.5 && abs(a.height - b.height) <= 0.5
    }

    private static func sameFrame(_ a: CGRect, _ b: CGRect) -> Bool {
        sameSize(a, b) && abs(a.minX - b.minX) <= 0.5 && abs(a.minY - b.minY) <= 0.5
    }

    // MARK: Focus

    private func focusComposeEditorIfNeeded() {
        guard model?.state.isCompose == true else { return }
        Task { @MainActor [weak self] in
            guard let self, let panel, let hosting else { return }
            if let editor = Self.editableTextView(in: hosting) {
                panel.makeFirstResponder(editor)
            }
        }
    }

    private static func editableTextView(in view: NSView) -> NSTextView? {
        if let textView = view as? NSTextView, textView.isEditable { return textView }
        for sub in view.subviews {
            if let found = editableTextView(in: sub) { return found }
        }
        return nil
    }
}
