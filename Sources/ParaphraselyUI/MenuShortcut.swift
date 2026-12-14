import AppKit
import SelectionKit

/// A key equivalent for a menu item.
public struct MenuShortcut: Equatable {
    public var keyEquivalent: String
    public var modifiers: NSEvent.ModifierFlags
}

extension MenuShortcut {
    /// The menu key equivalent for `hotkey`, or nil when the key has none a menu can show
    /// (Space, arrows and the like): a single printable ASCII character, or F1 to F20.
    public init?(hotkey: Hotkey) {
        guard let name = Hotkey.keyName(for: hotkey.keyCode) else { return nil }
        var key: String?
        if name.count == 1, let scalar = name.unicodeScalars.first, scalar.isASCII,
            scalar.value > 0x20, scalar.value < 0x7F
        {
            key = name.lowercased()
        } else if name.hasPrefix("F"), let number = Int(name.dropFirst()),
            (1...20).contains(number),
            let scalar = Unicode.Scalar(0xF704 + UInt32(number - 1))
        {
            key = String(Character(scalar))
        }
        guard let key else { return nil }
        var modifiers: NSEvent.ModifierFlags = []
        if hotkey.modifiers.contains(.control) { modifiers.insert(.control) }
        if hotkey.modifiers.contains(.option) { modifiers.insert(.option) }
        if hotkey.modifiers.contains(.shift) { modifiers.insert(.shift) }
        if hotkey.modifiers.contains(.command) { modifiers.insert(.command) }
        self.init(keyEquivalent: key, modifiers: modifiers)
    }
}
