import AppKit
import Observation
import ParaphraselyCore
import SwiftUI

/// Owns the panel window and shows it where the model asks; the live `PanelPresenting`.
@MainActor
public final class PanelController: PanelPresenting {
    /// How long to keep waiting after the panel gave up key status. The synthetic ⌘V goes to
    /// whichever window is key, and the source app needs a moment to take key status back.
    static let focusSettleDelay: Duration = .milliseconds(80)

    private let windows: AppWindows
    private var panel: PanelWindow?
    private var hosting: NSHostingView<PanelView>?
    private var model: PanelModel?

    init(windows: AppWindows) {
        self.windows = windows
    }

    /// Connects the model whose state the panel shows. Call once, before the first show.
    func attach(_ model: PanelModel) {
        self.model = model
        let hosting = NSHostingView(rootView: PanelView(model: model))
        let panel = PanelWindow(model: model)
        panel.contentView = hosting
        self.hosting = hosting
        self.panel = panel
        observeState()
    }

    // MARK: PanelPresenting

    public var isOwnAppActive: Bool { NSApp.isActive }

    public func showPanel(near anchor: CGRect?) {
        guard let panel, let hosting else { return }
        let size = fittingSize(of: hosting)
        let frame = PanelPlacement.frame(
            size: size, anchor: anchor, mouse: NSEvent.mouseLocation,
            screens: NSScreen.screens.map(\.visibleFrame))
        panel.setFrame(frame, display: false)
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.invalidateShadow()
        focusComposeEditorIfNeeded()
    }

    public func hidePanel() {
        panel?.orderOut(nil)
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

    /// Resizes to the content, keeping the top-left corner fixed and the panel on screen.
    private func stateChanged() {
        guard let panel, let hosting, panel.isVisible else { return }
        let size = fittingSize(of: hosting)
        let old = panel.frame
        guard abs(size.height - old.height) > 0.5 || abs(size.width - old.width) > 0.5 else {
            return
        }
        var frame = CGRect(
            x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height)
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
        if let visible {
            frame.origin.x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
            frame.origin.y = max(visible.minY, min(frame.minY, visible.maxY - frame.height))
        }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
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
