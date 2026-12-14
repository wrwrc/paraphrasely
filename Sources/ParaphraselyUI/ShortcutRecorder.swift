import AppKit
import ParaphraselyCore
import SelectionKit
import SwiftUI

/// A button-like field showing the current shortcut; click it, then type a new one.
public struct ShortcutRecorder: NSViewRepresentable {
    let model: SettingsModel
    private let display: String

    public init(model: SettingsModel) {
        self.model = model
        // Read here so the view that builds the recorder redraws when the shortcut changes.
        self.display = model.settings.hotkey.displayString
    }

    public func makeNSView(context: Context) -> RecorderField {
        RecorderField()
    }

    public func updateNSView(_ field: RecorderField, context: Context) {
        field.shortcutText = display
        field.onRecord = { [model] hotkey in model.setHotkey(hotkey) }
        field.onRecordingChange = { [model] recording in model.isRecordingShortcut = recording }
    }
}

/// The AppKit field behind ``ShortcutRecorder``.
public final class RecorderField: NSView {
    var shortcutText = "" { didSet { needsDisplay = true } }
    var onRecord: (Hotkey) -> Void = { _ in }
    var onRecordingChange: (Bool) -> Void = { _ in }

    private(set) var isRecording = false { didSet { needsDisplay = true } }
    private var liveHint: String? { didSet { needsDisplay = true } }

    private static let escapeKeyCode: UInt16 = 53

    public override var acceptsFirstResponder: Bool { true }
    public override var intrinsicContentSize: NSSize { NSSize(width: 150, height: 24) }

    public override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Shortcut")
    }

    public required init?(coder: NSCoder) { nil }

    public override func accessibilityValue() -> Any? {
        isRecording ? "Recording" : shortcutText
    }

    // MARK: Recording

    private func beginRecording() {
        guard !isRecording else { return }
        window?.makeFirstResponder(self)
        isRecording = true
        liveHint = nil
        onRecordingChange(true)
    }

    private func endRecording() {
        guard isRecording else { return }
        isRecording = false
        liveHint = nil
        onRecordingChange(false)
    }

    public override func mouseDown(with event: NSEvent) {
        if isRecording {
            endRecording()
        } else {
            beginRecording()
        }
    }

    public override func resignFirstResponder() -> Bool {
        endRecording()
        return super.resignFirstResponder()
    }

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { endRecording() }
        super.viewWillMove(toWindow: newWindow)
    }

    public override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        handle(event)
    }

    /// While recording, key combinations the menus would take (⌘Q and the like) are ours.
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, event.type == .keyDown else { return false }
        handle(event)
        return true
    }

    private func handle(_ event: NSEvent) {
        let plain = event.modifierFlags.intersection([.control, .option, .shift, .command])
        if event.keyCode == Self.escapeKeyCode, plain.isEmpty {
            endRecording()
            return
        }
        let hotkey = Hotkey(event: event)
        endRecording()
        onRecord(hotkey)
    }

    public override func flagsChanged(with event: NSEvent) {
        guard isRecording else {
            super.flagsChanged(with: event)
            return
        }
        let flags = event.modifierFlags
        var hint = ""
        if flags.contains(.control) { hint += "⌃" }
        if flags.contains(.option) { hint += "⌥" }
        if flags.contains(.shift) { hint += "⇧" }
        if flags.contains(.command) { hint += "⌘" }
        liveHint = hint.isEmpty ? nil : hint + "…"
    }

    // MARK: Drawing

    public override func draw(_ dirtyRect: NSRect) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let rect = bounds.insetBy(dx: 1, dy: 1)
            let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            NSColor.controlBackgroundColor.setFill()
            path.fill()
            if isRecording {
                NSColor.controlAccentColor.setStroke()
                path.lineWidth = 2
            } else {
                NSColor.separatorColor.setStroke()
                path.lineWidth = 1
            }
            path.stroke()

            let text = isRecording ? (liveHint ?? "Type shortcut…") : shortcutText
            let dimmed = isRecording && liveHint == nil
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13),
                .foregroundColor: dimmed ? NSColor.secondaryLabelColor : NSColor.labelColor,
            ]
            let size = (text as NSString).size(withAttributes: attributes)
            let origin = NSPoint(
                x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2)
            (text as NSString).draw(at: origin, withAttributes: attributes)
        }
    }
}
