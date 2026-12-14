import AppKit
import Carbon.HIToolbox

/// A global keyboard shortcut: a layout-independent virtual key code plus modifiers.
///
/// Encodes as `{"keyCode": 35, "modifiers": 3}`, which is stable for storing in `UserDefaults`.
public struct Hotkey: Sendable, Hashable, Codable {
    /// The modifier keys of a hotkey. The bits are this package's own, not Carbon's; use
    /// ``Hotkey/carbonModifiers`` to get Carbon's mask.
    public struct Modifiers: OptionSet, Sendable, Hashable, Codable {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    /// Virtual key code (Carbon `kVK_*`), layout-independent.
    public var keyCode: UInt32
    public var modifiers: Modifiers

    public init(keyCode: UInt32, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// ⌃⌥P
    public static let defaultHotkey = Hotkey(keyCode: 0x23, modifiers: [.control, .option])

    /// Builds a hotkey from a key code and Cocoa modifier flags; only ⌃⌥⇧⌘ are kept.
    public init(keyCode: UInt32, cocoaModifiers: NSEvent.ModifierFlags) {
        var modifiers: Modifiers = []
        if cocoaModifiers.contains(.control) { modifiers.insert(.control) }
        if cocoaModifiers.contains(.option) { modifiers.insert(.option) }
        if cocoaModifiers.contains(.shift) { modifiers.insert(.shift) }
        if cocoaModifiers.contains(.command) { modifiers.insert(.command) }
        self.init(keyCode: keyCode, modifiers: modifiers)
    }

    /// Builds a hotkey from a key-down event, for a shortcut recorder in the app's settings.
    public init(event: NSEvent) {
        self.init(keyCode: UInt32(event.keyCode), cocoaModifiers: event.modifierFlags)
    }

    /// Modifier symbols in the order ⌃⌥⇧⌘, then the key's name: "⌃⌥P", "⌘⇧F5", "⌥Space".
    public var displayString: String {
        var result = ""
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        result += Hotkey.keyName(for: keyCode) ?? ""
        return result
    }

    /// Whether the hotkey can be registered: at least one of ⌃ ⌥ ⌘, or a function key F1-F20
    /// (with any modifiers); and a named key.
    public var isValid: Bool {
        guard Hotkey.keyName(for: keyCode) != nil else { return false }
        if Hotkey.functionKeyCodes.contains(keyCode) { return true }
        return !modifiers.isDisjoint(with: [.control, .option, .command])
    }

    /// Carbon modifier mask (`cmdKey`, `optionKey`, `controlKey`, `shiftKey`).
    public var carbonModifiers: UInt32 {
        var mask = 0
        if modifiers.contains(.control) { mask |= controlKey }
        if modifiers.contains(.option) { mask |= optionKey }
        if modifiers.contains(.shift) { mask |= shiftKey }
        if modifiers.contains(.command) { mask |= cmdKey }
        return UInt32(mask)
    }

    /// The key's name alone ("P", "5", "F5", "←", "Space", "↩"); nil for a key code with no name.
    public static func keyName(for keyCode: UInt32) -> String? {
        keyNames[keyCode]
    }

    private static let functionKeyCodes: Set<UInt32> = [
        0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D,
        0x67, 0x6F, 0x69, 0x6B, 0x71, 0x6A, 0x40, 0x4F, 0x50, 0x5A,
    ]

    private static let keyNames: [UInt32: String] = [
        // Letters (ANSI positions).
        0x00: "A", 0x0B: "B", 0x08: "C", 0x02: "D", 0x0E: "E", 0x03: "F", 0x05: "G",
        0x04: "H", 0x22: "I", 0x26: "J", 0x28: "K", 0x25: "L", 0x2E: "M", 0x2D: "N",
        0x1F: "O", 0x23: "P", 0x0C: "Q", 0x0F: "R", 0x01: "S", 0x11: "T", 0x20: "U",
        0x09: "V", 0x0D: "W", 0x07: "X", 0x10: "Y", 0x06: "Z",
        // Digits.
        0x1D: "0", 0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4",
        0x17: "5", 0x16: "6", 0x1A: "7", 0x1C: "8", 0x19: "9",
        // Punctuation.
        0x1B: "-", 0x18: "=", 0x21: "[", 0x1E: "]", 0x29: ";", 0x27: "'",
        0x2B: ",", 0x2F: ".", 0x2C: "/", 0x2A: "\\", 0x32: "`",
        // Function keys.
        0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6",
        0x62: "F7", 0x64: "F8", 0x65: "F9", 0x6D: "F10", 0x67: "F11", 0x6F: "F12",
        0x69: "F13", 0x6B: "F14", 0x71: "F15", 0x6A: "F16", 0x40: "F17", 0x4F: "F18",
        0x50: "F19", 0x5A: "F20",
        // Arrows.
        0x7B: "←", 0x7C: "→", 0x7E: "↑", 0x7D: "↓",
        // Editing and navigation.
        0x31: "Space", 0x24: "↩", 0x30: "⇥", 0x33: "⌫", 0x75: "⌦", 0x35: "⎋",
        0x73: "↖", 0x77: "↘", 0x74: "⇞", 0x79: "⇟", 0x4C: "⌤",
    ]
}
