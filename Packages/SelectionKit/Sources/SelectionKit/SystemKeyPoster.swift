import Carbon.HIToolbox
import CoreGraphics

/// Posts ⌘C and ⌘V to the system and reports secure event input.
@MainActor
public final class SystemKeyPoster: KeyEventPoster {
    public init() {}

    public func isSecureInputActive() -> Bool {
        IsSecureEventInputEnabled()
    }

    public func post(_ keystroke: SyntheticKeystroke) -> Bool {
        let keyCode: Int
        switch keystroke {
        case .copy: keyCode = kVK_ANSI_C
        case .paste: keyCode = kVK_ANSI_V
        }
        // A private source so modifiers the user is holding (the hotkey's ⌃⌥) do not leak in.
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(
                keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: true),
              let up = CGEvent(
                keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: false)
        else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }
}
