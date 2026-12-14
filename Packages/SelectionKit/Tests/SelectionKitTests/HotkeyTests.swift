import AppKit
import Carbon.HIToolbox
import Testing

@testable import SelectionKit

@Suite struct HotkeyTests {
    private func hk(_ code: Int, _ mods: Hotkey.Modifiers = []) -> Hotkey {
        Hotkey(keyCode: UInt32(code), modifiers: mods)
    }

    @Test func codableRoundTripJSONAndPlist() throws {
        let samples = [
            Hotkey.defaultHotkey,
            hk(kVK_F5),
            hk(kVK_Space, [.option, .shift]),
            hk(kVK_ANSI_Slash, [.control, .option, .shift, .command]),
        ]
        for sample in samples {
            let json = try JSONEncoder().encode(sample)
            #expect(try JSONDecoder().decode(Hotkey.self, from: json) == sample)
            let plist = try PropertyListEncoder().encode(sample)
            #expect(try PropertyListDecoder().decode(Hotkey.self, from: plist) == sample)
        }
    }

    @Test func jsonShapeIsKeyCodeAndModifiers() throws {
        let data = try JSONEncoder().encode(Hotkey.defaultHotkey)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Int])
        #expect(object == ["keyCode": 35, "modifiers": 3])
        let decoded = try JSONDecoder().decode(
            Hotkey.self, from: Data(#"{"keyCode": 35, "modifiers": 3}"#.utf8))
        #expect(decoded == .defaultHotkey)
    }

    @Test func displayStrings() {
        #expect(Hotkey.defaultHotkey.displayString == "⌃⌥P")
        #expect(hk(kVK_ANSI_5, .command).displayString == "⌘5")
        #expect(hk(kVK_F1).displayString == "F1")
        #expect(hk(kVK_F12, .shift).displayString == "⇧F12")
        #expect(hk(kVK_LeftArrow, .control).displayString == "⌃←")
        #expect(hk(kVK_RightArrow, .control).displayString == "⌃→")
        #expect(hk(kVK_UpArrow, .control).displayString == "⌃↑")
        #expect(hk(kVK_DownArrow, .control).displayString == "⌃↓")
        #expect(hk(kVK_Space, .option).displayString == "⌥Space")
        #expect(hk(kVK_Return, .control).displayString == "⌃↩")
        #expect(hk(kVK_F5, [.command, .shift]).displayString == "⇧⌘F5")
    }

    @Test func modifierSymbolsAndOrder() {
        #expect(hk(kVK_ANSI_A, .control).displayString == "⌃A")
        #expect(hk(kVK_ANSI_A, .option).displayString == "⌥A")
        #expect(hk(kVK_ANSI_A, .shift).displayString == "⇧A")
        #expect(hk(kVK_ANSI_A, .command).displayString == "⌘A")
        let all: Hotkey.Modifiers = [.command, .shift, .option, .control]
        #expect(hk(kVK_ANSI_A, all).displayString == "⌃⌥⇧⌘A")
    }

    @Test func keyNames() {
        #expect(Hotkey.keyName(for: UInt32(kVK_ANSI_P)) == "P")
        #expect(Hotkey.keyName(for: UInt32(kVK_ANSI_Grave)) == "`")
        #expect(Hotkey.keyName(for: UInt32(kVK_ANSI_Backslash)) == "\\")
        #expect(Hotkey.keyName(for: UInt32(kVK_F19)) == "F19")
        #expect(Hotkey.keyName(for: UInt32(kVK_ForwardDelete)) == "⌦")
        #expect(Hotkey.keyName(for: UInt32(kVK_ANSI_KeypadEnter)) == "⌤")
        #expect(Hotkey.keyName(for: 0xFFFF) == nil)
    }

    @Test func letterAndDigitCodesMatchCarbon() {
        let expected: [Int: String] = [
            kVK_ANSI_A: "A", kVK_ANSI_Z: "Z", kVK_ANSI_M: "M", kVK_ANSI_0: "0",
            kVK_ANSI_9: "9", kVK_ANSI_Equal: "=", kVK_ANSI_Minus: "-",
            kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]", kVK_ANSI_Semicolon: ";",
            kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
            kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_Escape: "⎋", kVK_Home: "↖", kVK_End: "↘",
            kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_F20: "F20", kVK_F13: "F13",
        ]
        for (code, name) in expected {
            #expect(Hotkey.keyName(for: UInt32(code)) == name)
        }
    }

    @Test func validity() {
        #expect(Hotkey.defaultHotkey.isValid)
        #expect(!hk(kVK_ANSI_P).isValid)
        #expect(!hk(kVK_ANSI_P, .shift).isValid)
        #expect(hk(kVK_F5).isValid)
        #expect(hk(kVK_ANSI_P, .command).isValid)
        #expect(!hk(0xFFFF, .command).isValid)
    }

    @Test func carbonModifiers() {
        #expect(hk(0, .control).carbonModifiers == UInt32(controlKey))
        #expect(hk(0, .option).carbonModifiers == UInt32(optionKey))
        #expect(hk(0, .shift).carbonModifiers == UInt32(shiftKey))
        #expect(hk(0, .command).carbonModifiers == UInt32(cmdKey))
        #expect(hk(0, []).carbonModifiers == 0)
    }

    @Test func cocoaModifiersKeepOnlyTheFour() {
        let flags: NSEvent.ModifierFlags = [.capsLock, .function, .numericPad, .command, .shift]
        let hotkey = Hotkey(keyCode: 35, cocoaModifiers: flags)
        #expect(hotkey.modifiers == [.command, .shift])
        let all = Hotkey(keyCode: 35, cocoaModifiers: [.control, .option, .shift, .command])
        #expect(all.modifiers == [.control, .option, .shift, .command])
    }
}

@MainActor
@Suite struct HotkeyCenterTests {
    @Test func invalidHotkeyThrowsAndRegistersNothing() {
        let center = HotkeyCenter()
        let invalid = Hotkey(keyCode: UInt32(kVK_ANSI_P), modifiers: .shift)
        #expect(throws: HotkeyError.invalid) {
            try center.register(invalid) {}
        }
        #expect(center.hotkey == nil)
    }

    @Test func registerAndUnregister() throws {
        let center = HotkeyCenter()
        defer { center.unregister() }
        let hotkey = Hotkey(
            keyCode: UInt32(kVK_F19), modifiers: [.control, .option, .shift, .command])
        try center.register(hotkey) {}
        #expect(center.hotkey == hotkey)
        center.unregister()
        #expect(center.hotkey == nil)
    }
}
