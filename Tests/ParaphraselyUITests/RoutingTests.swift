import AppKit
import SelectionKit
import Testing

@testable import ParaphraselyUI

struct KeyRoutingTests {
    private func action(
        _ keyCode: UInt16, _ character: String = "", _ modifiers: NSEvent.ModifierFlags = [],
        replace: Bool = false, copy: Bool = false, again: Bool = false, compose: Bool = false,
        responder: ResponderKind = .none, selection: Bool = false, marked: Bool = false
    ) -> PanelKeyAction {
        PanelKeyRouting.action(
            for: PanelKey(keyCode: keyCode, character: character, modifiers: modifiers),
            canReplace: replace, canCopy: copy, canTryAgain: again, isCompose: compose,
            context: PanelKeyContext(
                responder: responder, hasSelection: selection, hasMarkedText: marked))
    }

    @Test func escapeCloses() {
        #expect(action(53) == .close)
        #expect(action(53, "", .shift) == .passThrough)
    }

    @Test func returnReplacesOnlyWhenOfferedAndNotTyping() {
        #expect(action(36, replace: true) == .replace)
        #expect(action(76, replace: true) == .replace)
        #expect(action(36, replace: false) == .passThrough)
        #expect(action(36, replace: true, responder: .editableText) == .passThrough)
        #expect(action(36, replace: true, responder: .readOnlyText) == .replace)
    }

    @Test func commandReturnParaphrasesInCompose() {
        #expect(action(36, "", .command, compose: true) == .paraphrase)
        #expect(action(36, "", .command, compose: false) == .passThrough)
    }

    @Test func tryAgainNeedsOffer() {
        #expect(action(15, "r", .command, again: true) == .tryAgain)
        #expect(action(15, "r", .command, again: false) == .passThrough)
    }

    @Test func copyPrefersASelection() {
        #expect(action(8, "c", .command, copy: true, selection: true) == .edit(.copy))
        #expect(action(8, "c", .command, copy: true) == .copyResult)
        #expect(action(8, "c", .command, copy: false) == .passThrough)
        #expect(action(8, "C", .command, copy: true) == .copyResult)
    }

    @Test func editCommandsOnlyWhereTheyApply() {
        #expect(action(0, "a", .command, responder: .editableText) == .edit(.selectAll))
        #expect(action(0, "a", .command, responder: .readOnlyText) == .edit(.selectAll))
        #expect(action(0, "a", .command) == .passThrough)
        #expect(action(7, "x", .command, responder: .editableText) == .edit(.cut))
        #expect(action(7, "x", .command, responder: .readOnlyText) == .passThrough)
        #expect(action(9, "v", .command, responder: .editableText) == .edit(.paste))
        #expect(action(9, "v", .command, responder: .readOnlyText) == .passThrough)
        #expect(action(6, "z", .command, responder: .editableText) == .edit(.undo))
        #expect(action(6, "z", [.command, .shift], responder: .editableText) == .edit(.redo))
    }

    @Test func inputMethodCompositionKeepsItsKeys() {
        #expect(action(53, marked: true) == .passThrough)
        #expect(action(36, replace: true, marked: true) == .passThrough)
    }

    @Test func otherModifiersAreNotOurs() {
        #expect(action(8, "c", [.command, .option], copy: true) == .passThrough)
        #expect(action(15, "r", [.command, .control], again: true) == .passThrough)
    }
}

struct MenuShortcutTests {
    @Test func lettersAndDigitsAreLowercased() {
        let shortcut = MenuShortcut(hotkey: .defaultHotkey)
        #expect(shortcut == MenuShortcut(keyEquivalent: "p", modifiers: [.control, .option]))
        let digit = Hotkey(keyCode: 0x12, modifiers: [.command, .shift])
        #expect(
            MenuShortcut(hotkey: digit)
                == MenuShortcut(keyEquivalent: "1", modifiers: [.command, .shift]))
    }

    @Test func punctuationMaps() {
        let hotkey = Hotkey(keyCode: 0x2B, modifiers: [.command])
        #expect(MenuShortcut(hotkey: hotkey)?.keyEquivalent == ",")
    }

    @Test func functionKeysMapToPrivateUseScalars() {
        let f1 = Hotkey(keyCode: 0x7A, modifiers: [])
        #expect(MenuShortcut(hotkey: f1)?.keyEquivalent == "\u{F704}")
        let f20 = Hotkey(keyCode: 0x5A, modifiers: [.option])
        #expect(MenuShortcut(hotkey: f20)?.keyEquivalent == "\u{F717}")
    }

    @Test func keysWithoutAMenuFormHaveNone() {
        #expect(MenuShortcut(hotkey: Hotkey(keyCode: 0x31, modifiers: [.option])) == nil)
        #expect(MenuShortcut(hotkey: Hotkey(keyCode: 0x7B, modifiers: [.command])) == nil)
        #expect(MenuShortcut(hotkey: Hotkey(keyCode: 0x24, modifiers: [.command])) == nil)
    }
}
