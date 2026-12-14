import AppKit
import Carbon.HIToolbox
import PropertyKit
import Testing

@testable import SelectionKit

// MARK: - Hotkey

private enum HotkeyGen {
    /// Mostly key codes in the real virtual-key range (many named), sometimes any `UInt32`.
    static let keyCode: Gen<UInt32> = .frequency([
        (4, .uint32(in: 0...0x7F)),
        (1, .uint32(in: 0...UInt32.max)),
    ])

    static let modifiers: Gen<Hotkey.Modifiers> = Gen.uint32(in: 0...15).map {
        Hotkey.Modifiers(rawValue: $0)
    }

    static let hotkey: Gen<Hotkey> = zip(keyCode, modifiers).map {
        Hotkey(keyCode: $0.0, modifiers: $0.1)
    }
}

@Suite struct HotkeyPropertyTests {
    /// For any key code and any modifier raw value, encoding a `Hotkey` as JSON and decoding it
    /// again yields an equal `Hotkey`.
    @Test func codableRoundTrips() throws {
        let gen = zip(
            HotkeyGen.keyCode, Gen.uint32(in: 0...UInt32.max).map { Hotkey.Modifiers(rawValue: $0) }
        ).map { Hotkey(keyCode: $0.0, modifiers: $0.1) }
        try forAll(gen) { hotkey in
            let data = try JSONEncoder().encode(hotkey)
            let decoded = try JSONDecoder().decode(Hotkey.self, from: data)
            try ensureEqual(decoded, hotkey)
        }
    }

    /// For any hotkey, `displayString` is the symbols of exactly the set modifiers, in the order
    /// ⌃ ⌥ ⇧ ⌘, followed by the key's name (nothing when the key code has no name).
    @Test func displayStringOrdersModifierSymbols() throws {
        try forAll(HotkeyGen.hotkey) { hotkey in
            var expected = ""
            if hotkey.modifiers.contains(.control) { expected += "⌃" }
            if hotkey.modifiers.contains(.option) { expected += "⌥" }
            if hotkey.modifiers.contains(.shift) { expected += "⇧" }
            if hotkey.modifiers.contains(.command) { expected += "⌘" }
            expected += Hotkey.keyName(for: hotkey.keyCode) ?? ""
            let shown = hotkey.displayString
            try ensureEqual(shown, expected)

            // The symbols present appear in ⌃⌥⇧⌘ relative order, each exactly when set.
            let symbols: [(Character, Hotkey.Modifiers)] = [
                ("⌃", .control), ("⌥", .option), ("⇧", .shift), ("⌘", .command),
            ]
            let name = Hotkey.keyName(for: hotkey.keyCode) ?? ""
            try ensure(shown.hasSuffix(name), "display string must end with the key name")
            let prefix = shown.dropLast(name.count)
            let present = symbols.filter { prefix.contains($0.0) }
            try ensureEqual(
                present.map(\.1.rawValue),
                symbols.filter { hotkey.modifiers.contains($0.1) }
                    .map(\.1.rawValue))
            try ensureEqual(prefix.count, present.count, "no other symbol before the key name")
            let positions = present.map { symbol in prefix.firstIndex(of: symbol.0)! }
            try ensure(positions == positions.sorted(), "symbols out of order in \(shown)")
        }
    }

    /// For any hotkey, `carbonModifiers` has exactly the Carbon bit (`controlKey`, `optionKey`,
    /// `shiftKey`, `cmdKey`) of each modifier that is set and no other bit.
    @Test func carbonModifiersMatchCarbonBits() throws {
        try forAll(HotkeyGen.hotkey) { hotkey in
            let pairs: [(Hotkey.Modifiers, Int)] = [
                (.control, controlKey), (.option, optionKey), (.shift, shiftKey),
                (.command, cmdKey),
            ]
            var mask = 0
            for (modifier, bit) in pairs where hotkey.modifiers.contains(modifier) { mask |= bit }
            try ensureEqual(hotkey.carbonModifiers, UInt32(mask))
        }
    }

    /// Building a hotkey from Cocoa flags keeps exactly ⌃⌥⇧⌘: flags derived from any modifier
    /// set, plus any of caps lock, function and numeric pad, give back the same modifier set.
    @Test func cocoaModifiersRoundTrip() throws {
        let extras: [NSEvent.ModifierFlags] = [.capsLock, .function, .numericPad]
        let gen = zip(HotkeyGen.keyCode, HotkeyGen.modifiers, Gen.int(in: 0...7))
        try forAll(gen) { (code, modifiers, extraBits) in
            var flags: NSEvent.ModifierFlags = []
            if modifiers.contains(.control) { flags.insert(.control) }
            if modifiers.contains(.option) { flags.insert(.option) }
            if modifiers.contains(.shift) { flags.insert(.shift) }
            if modifiers.contains(.command) { flags.insert(.command) }
            for (index, extra) in extras.enumerated() where extraBits & (1 << index) != 0 {
                flags.insert(extra)
            }
            let hotkey = Hotkey(keyCode: code, cocoaModifiers: flags)
            try ensureEqual(hotkey, Hotkey(keyCode: code, modifiers: modifiers))
        }
    }

    /// A hotkey is valid exactly when its key code has a name and either the key is a function
    /// key F1-F20 or at least one of ⌃ ⌥ ⌘ is set.
    @Test func isValidRule() throws {
        try forAll(HotkeyGen.hotkey) { hotkey in
            let name = Hotkey.keyName(for: hotkey.keyCode)
            let isFunctionKey =
                name.map {
                    $0.count >= 2 && $0.hasPrefix("F") && $0.dropFirst().allSatisfy(\.isNumber)
                }
                ?? false
            let expected =
                name != nil
                && (isFunctionKey
                    || !hotkey.modifiers.isDisjoint(with: [
                        .control, .option, .command,
                    ]))
            try ensureEqual(hotkey.isValid, expected)
        }
    }
}

// MARK: - SelectionService

/// What the fake's ⌘C puts on the pasteboard.
private enum CopyOutcome: Sendable, CustomStringConvertible {
    case nothing, empty
    case text(String)

    var description: String {
        switch self {
        case .nothing: "nothing"
        case .empty: "empty"
        case .text(let text): "text(\(String(reflecting: text)))"
        }
    }
}

extension Result {
    fileprivate var isFailure: Bool {
        if case .failure = self { return true }
        return false
    }
}

private enum PriorBoard: Sendable {
    case empty
    case text(String)
    case multiple

    var items: [[PasteboardSnapshot.Entry]] {
        switch self {
        case .empty:
            return []
        case .text(let text):
            return [[.init(type: "public.utf8-plain-text", data: Data(text.utf8))]]
        case .multiple:
            return [
                [
                    .init(type: "public.utf8-plain-text", data: Data("user".utf8)),
                    .init(type: "public.rtf", data: Data("{\\rtf1}".utf8)),
                ],
                [.init(type: "public.png", data: Data([0x89, 0x50, 0x00, 0xFF]))],
            ]
        }
    }
}

private enum SetBehaviourSpec: Sendable {
    case applies, acceptsButIgnores, fails

    var fake: FakeAccessibility.SetBehaviour {
        switch self {
        case .applies: .applies
        case .acceptsButIgnores: .acceptsButIgnores
        case .fails: .fails
        }
    }
}

/// A plain description of one randomly configured world for `SelectionService`.
private struct World: Sendable, CustomStringConvertible {
    var trusted: Bool
    var hasFocusedElement: Bool
    var elementPid: pid_t?
    var frontmost: pid_t?
    var isSecure: Bool
    var selectedText: String?
    var hasValue: Bool
    var hasRange: Bool
    var isSettable: Bool
    var setBehaviour: SetBehaviourSpec
    var secureInput: Bool
    var copyOutcome: CopyOutcome
    var postResult: Bool
    var prior: PriorBoard
    var failSetString: Bool
    // Replace only.
    var captureMethod: CaptureMethod
    var captureHasElement: Bool
    var capturePid: pid_t
    var sourceRunning: Bool
    var activationBringsToFront: Bool
    var replacement: String

    var description: String {
        "World(trusted: \(trusted), hasFocusedElement: \(hasFocusedElement), "
            + "elementPid: \(String(describing: elementPid)), "
            + "frontmost: \(String(describing: frontmost)), isSecure: \(isSecure), "
            + "selectedText: \(String(reflecting: selectedText)), hasValue: \(hasValue), "
            + "hasRange: \(hasRange), isSettable: \(isSettable), setBehaviour: \(setBehaviour), "
            + "secureInput: \(secureInput), copyOutcome: \(copyOutcome), "
            + "postResult: \(postResult), prior: \(prior), failSetString: \(failSetString), "
            + "captureMethod: \(captureMethod), captureHasElement: \(captureHasElement), "
            + "capturePid: \(capturePid), sourceRunning: \(sourceRunning), "
            + "activationBringsToFront: \(activationBringsToFront), "
            + "replacement: \(String(reflecting: replacement)))"
    }
}

private enum WorldGen {
    static let pid: Gen<pid_t> = .element(of: [100, 200])
    static let text: Gen<String> = .oneOf([
        .element(of: ["hello", "say hello there", "a"]), Gen.text(length: 1...12),
    ])
    static let method: Gen<CaptureMethod> = .element(of: [.accessibility, .copyFallback])
    static let copyOutcome: Gen<CopyOutcome> = .frequency([
        (1, .constant(.nothing)), (1, .constant(.empty)), (3, text.map { .text($0) }),
    ])
    static let prior: Gen<PriorBoard> = .frequency([
        (1, .constant(.empty)), (2, text.map { .text($0) }), (2, .constant(.multiple)),
    ])
    static let setBehaviour: Gen<SetBehaviourSpec> = .frequency([
        (3, .constant(.applies)), (1, .constant(.acceptsButIgnores)), (1, .constant(.fails)),
    ])
    static let selectedText: Gen<String?> = .frequency([
        (1, .constant(nil)), (1, .constant("")), (4, text.map { Optional($0) }),
    ])

    /// Weights each flag towards the path where the service does real work.
    static func flag(_ trueWeight: Int, _ falseWeight: Int) -> Gen<Bool> {
        .frequency([(trueWeight, .constant(true)), (falseWeight, .constant(false))])
    }

    static let world: Gen<World> = Gen { g in
        World(
            trusted: flag(9, 1).generate(using: &g),
            hasFocusedElement: flag(8, 2).generate(using: &g),
            elementPid: pid.optional.generate(using: &g),
            frontmost: pid.optional.generate(using: &g),
            isSecure: flag(1, 3).generate(using: &g),
            selectedText: selectedText.generate(using: &g),
            hasValue: Gen.bool.generate(using: &g),
            hasRange: Gen.bool.generate(using: &g),
            isSettable: flag(4, 1).generate(using: &g),
            setBehaviour: setBehaviour.generate(using: &g),
            secureInput: flag(1, 3).generate(using: &g),
            copyOutcome: copyOutcome.generate(using: &g),
            postResult: flag(9, 1).generate(using: &g),
            prior: prior.generate(using: &g),
            failSetString: flag(1, 5).generate(using: &g),
            captureMethod: method.generate(using: &g),
            captureHasElement: flag(4, 1).generate(using: &g),
            capturePid: pid.generate(using: &g),
            sourceRunning: flag(9, 1).generate(using: &g),
            activationBringsToFront: flag(4, 1).generate(using: &g),
            replacement: text.generate(using: &g))
    }

    /// The same, with a focused secure element (also the element of a replaced capture).
    static let secureWorld: Gen<World> = world.map {
        var w = $0
        w.isSecure = true
        w.hasFocusedElement = true
        w.captureHasElement = true
        return w
    }

    /// The same, with a copy-fallback capture.
    static let copyFallbackWorld: Gen<World> = world.map {
        var w = $0
        w.captureMethod = .copyFallback
        return w
    }
}

/// A service over fakes built from a `World`.
@MainActor
private struct Rig {
    let ax = FakeAccessibility()
    let pasteboard: FakePasteboard
    let keys = FakeKeyPoster()
    let apps = FakeApps()
    let element = FakeElement()
    let ref: ElementRef
    let service: SelectionService
    let world: World

    init(_ world: World) {
        self.world = world
        pasteboard = FakePasteboard(items: world.prior.items)
        ref = ElementRef(element)
        service = SelectionService(
            accessibility: ax, pasteboard: pasteboard, keys: keys, apps: apps,
            configuration: SelectionConfiguration(
                copyTimeout: .milliseconds(10), pollInterval: .milliseconds(1),
                pasteSettleDelay: .milliseconds(1), activationTimeout: .milliseconds(10)))

        ax.trusted = world.trusted
        ax.setBehaviour = world.setBehaviour.fake
        element.pid = world.elementPid
        element.isSecure = world.isSecure
        element.selectedText = world.selectedText
        element.isSettable = world.isSettable
        if world.hasRange { element.selectedRange = SelectionRange(location: 2, length: 3) }
        if world.hasValue { element.value = "ab" + (world.selectedText ?? "") + "cd" }
        if world.hasFocusedElement { ax.focused = ref }
        apps.frontmost = world.frontmost
        apps.running = world.sourceRunning ? [100, 200] : []
        apps.activationBringsToFront = world.activationBringsToFront
        keys.secureInput = world.secureInput
        keys.postResult = world.postResult
        pasteboard.failSetString = world.failSetString
        let pasteboard = pasteboard
        keys.onPost = { keystroke in
            guard keystroke == .copy else { return }
            switch world.copyOutcome {
            case .nothing: break
            case .empty: pasteboard.externalWrite(string: "")
            case .text(let text): pasteboard.externalWrite(string: text)
            }
        }
    }

    /// A capture as `capture()` would have made it from this world's front app.
    var capture: Capture {
        Capture(
            text: world.selectedText ?? "x", source: apps.describe(world.capturePid),
            element: world.captureHasElement ? ref : nil,
            selectedRange: world.hasRange ? SelectionRange(location: 2, length: 3) : nil,
            bounds: nil, method: world.captureMethod)
    }

    func capturing() async -> Result<Capture, CaptureError> {
        do { return .success(try await service.capture()) } catch { return .failure(error) }
    }

    func replacing() async -> Result<ReplaceMethod, ReplaceError> {
        do { return .success(try await service.replace(capture, with: world.replacement)) } catch {
            return .failure(error)
        }
    }
}

@MainActor
@Suite struct SelectionServicePropertyTests {
    /// After any `capture()`, whether it returns or throws, the pasteboard holds exactly the
    /// items it held before.
    @MainActor @Test func capturePreservesPasteboard() async throws {
        try await forAll(WorldGen.world) { world in
            let rig = Rig(world)
            let before = rig.pasteboard.items
            let result = await rig.capturing()
            try ensureEqual(rig.pasteboard.items, before, "pasteboard after \(result)")
        }
    }

    /// After any `replace(_:with:)`, whether it returns or throws, the pasteboard holds exactly
    /// the items it held before.
    @MainActor @Test func replacePreservesPasteboard() async throws {
        try await forAll(WorldGen.world) { world in
            let rig = Rig(world)
            let before = rig.pasteboard.items
            let result = await rig.replacing()
            try ensureEqual(rig.pasteboard.items, before, "pasteboard after \(result)")
        }
    }

    /// With a secure (password) element, `capture()` reads no selected text and posts no key
    /// event, never succeeds, and fails with `.secureField` whenever the front app is known.
    @MainActor @Test func captureOfSecureElementReadsAndPostsNothing() async throws {
        try await forAll(WorldGen.secureWorld) { world in
            let rig = Rig(world)
            let result = await rig.capturing()
            try ensureEqual(rig.ax.readCalls, 0, "selectedText reads")
            try ensureEqual(rig.keys.posted, [], "posted keystrokes")
            try ensureEqual(rig.ax.setCalls, [], "set calls")
            try ensure(result.isFailure, "captured a secure field: \(result)")
            if world.trusted && (world.elementPid != nil || world.frontmost != nil) {
                try ensure(result == .failure(.secureField), "expected secureField, got \(result)")
            }
        }
    }

    /// With a secure (password) element in the capture, `replace(_:with:)` writes nothing
    /// through Accessibility, reads no selected text, posts no key event, puts nothing on the
    /// pasteboard, and never succeeds.
    @MainActor @Test func replaceOfSecureElementWritesAndPostsNothing() async throws {
        try await forAll(WorldGen.secureWorld) { world in
            let rig = Rig(world)
            let result = await rig.replacing()
            try ensureEqual(rig.ax.readCalls, 0, "selectedText reads")
            try ensureEqual(rig.keys.posted, [], "posted keystrokes")
            try ensureEqual(rig.ax.setCalls, [], "set calls")
            try ensureEqual(rig.pasteboard.setStrings, [], "pasteboard writes")
            try ensure(result.isFailure, "replaced in a secure field: \(result)")
        }
    }

    /// Replacing a capture made by the copy fallback never writes through Accessibility (no
    /// `setSelectedText`, no `setSelectedRange`), and never reports the Accessibility method.
    @MainActor @Test func copyFallbackCaptureIsNeverReplacedThroughAccessibility() async throws {
        try await forAll(WorldGen.copyFallbackWorld) { world in
            let rig = Rig(world)
            let result = await rig.replacing()
            try ensureEqual(rig.ax.setCalls, [], "set calls")
            try ensure(result != .success(.accessibility), "reported Accessibility replace")
        }
    }

    /// When `replace` returns `.accessibility`, it put no text on the pasteboard and posted no
    /// key event; when it returns `.pasteFallback`, it posted exactly one ⌘V and nothing else.
    @MainActor @Test func replaceMethodMatchesWhatWasDone() async throws {
        try await forAll(WorldGen.world) { world in
            let rig = Rig(world)
            switch await rig.replacing() {
            case .success(.accessibility):
                try ensureEqual(rig.keys.posted, [], "keystrokes after AX replace")
                try ensureEqual(rig.pasteboard.setStrings, [], "pasteboard writes after AX")
            case .success(.pasteFallback):
                try ensureEqual(rig.keys.posted, [.paste], "keystrokes after paste fallback")
                try ensureEqual(rig.pasteboard.setStrings, [world.replacement])
            case .failure:
                try ensure(!rig.keys.posted.contains(.copy), "⌘C posted by replace")
            }
        }
    }

    /// Secure event input only blocks the keystroke fallbacks: with a trusted client, a known
    /// front app and a non-secure focused element whose selected text is non-empty, `capture()`
    /// succeeds through Accessibility whether or not secure input is active, posting nothing.
    @MainActor @Test func secureInputNeverBlocksAccessibilityCapture() async throws {
        let gen = WorldGen.world.map { (world: World) -> World in
            var w = world
            w.trusted = true
            w.hasFocusedElement = true
            w.isSecure = false
            w.elementPid = 100
            w.selectedText = "picked"
            return w
        }
        try await forAll(gen) { world in
            let rig = Rig(world)
            let result = await rig.capturing()
            try ensure(!result.isFailure, "failed: \(result)")
            guard case .success(let capture) = result else { return }
            try ensureEqual(capture.method, .accessibility)
            try ensureEqual(capture.text, "picked")
            try ensureEqual(rig.keys.posted, [], "posted keystrokes")
        }
    }
}
