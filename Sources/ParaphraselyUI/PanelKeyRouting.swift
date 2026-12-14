import AppKit

/// What kind of responder holds the keyboard inside the panel.
public enum ResponderKind: Sendable, Equatable {
    case none
    /// A text view the person cannot edit (the result).
    case readOnlyText
    /// A text view the person types in (the compose box).
    case editableText
}

/// A standard edit command the panel forwards to its first responder.
public enum EditCommand: Sendable, Equatable {
    case cut, copy, paste, selectAll, undo, redo
}

/// What the panel does with a key press.
public enum PanelKeyAction: Sendable, Equatable {
    case close, replace, paraphrase, tryAgain, copyResult
    case edit(EditCommand)
    /// The key is not the panel's; the responder chain gets it.
    case passThrough
}

/// A key press, reduced to what routing needs.
public struct PanelKey: Sendable, Equatable {
    public var keyCode: UInt16
    /// The key's character without modifiers, lowercased.
    public var character: String
    public var modifiers: NSEvent.ModifierFlags

    public init(keyCode: UInt16, character: String, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.character = character.lowercased()
        self.modifiers = modifiers.intersection([.command, .option, .control, .shift])
    }

    public init(event: NSEvent) {
        self.init(
            keyCode: event.keyCode, character: event.charactersIgnoringModifiers ?? "",
            modifiers: event.modifierFlags)
    }
}

/// What the keyboard is doing inside the panel, apart from the key itself.
public struct PanelKeyContext: Sendable, Equatable {
    public var responder: ResponderKind
    /// Whether the responder has a non-empty text selection.
    public var hasSelection: Bool
    /// Whether an input method is composing text (Return and Esc then belong to it).
    public var hasMarkedText: Bool

    public init(responder: ResponderKind, hasSelection: Bool, hasMarkedText: Bool) {
        self.responder = responder
        self.hasSelection = hasSelection
        self.hasMarkedText = hasMarkedText
    }
}

/// The panel's key handling as a pure decision. A non-activating panel gets no menu key
/// equivalents, so the panel routes its keys itself.
public enum PanelKeyRouting {
    static let escape: UInt16 = 53
    static let returnKeys: Set<UInt16> = [36, 76]

    public static func action(
        for key: PanelKey,
        canReplace: Bool, canCopy: Bool, canTryAgain: Bool, isCompose: Bool,
        context: PanelKeyContext
    ) -> PanelKeyAction {
        if context.hasMarkedText { return .passThrough }
        let mods = key.modifiers
        if key.keyCode == escape, mods.isEmpty { return .close }
        if returnKeys.contains(key.keyCode) {
            if mods == [.command] { return isCompose ? .paraphrase : .passThrough }
            if mods.isEmpty, context.responder != .editableText, canReplace { return .replace }
            return .passThrough
        }
        let editable = context.responder == .editableText
        if mods == [.command, .shift], key.character == "z" {
            return editable ? .edit(.redo) : .passThrough
        }
        guard mods == [.command] else { return .passThrough }
        switch key.character {
        case "r":
            return canTryAgain ? .tryAgain : .passThrough
        case "c":
            if context.hasSelection { return .edit(.copy) }
            return canCopy ? .copyResult : .passThrough
        case "a":
            return context.responder == .none ? .passThrough : .edit(.selectAll)
        case "x":
            return editable ? .edit(.cut) : .passThrough
        case "v":
            return editable ? .edit(.paste) : .passThrough
        case "z":
            return editable ? .edit(.undo) : .passThrough
        default:
            return .passThrough
        }
    }
}
