import CoreGraphics
import Foundation
import SelectionKit

/// The state of one fake Accessibility element.
@MainActor
final class FakeElement {
    var pid: pid_t? = 100
    var isSecure = false
    var selectedText: String?
    var selectedRange: SelectionRange?
    var bounds: CGRect?
    var value: String?
    var isSettable = true
}

@MainActor
final class FakeAccessibility: AccessibilityClient {
    enum SetBehaviour { case applies, acceptsButIgnores, fails }
    enum SetCall: Equatable {
        case range(SelectionRange)
        case text(String)
    }

    var trusted = true
    var focused: ElementRef?
    var setBehaviour = SetBehaviour.applies
    private(set) var setCalls: [SetCall] = []
    private(set) var readCalls = 0

    func element(_ ref: ElementRef) -> FakeElement { ref.raw as! FakeElement }

    func isTrusted() -> Bool { trusted }
    func focusedElement() -> ElementRef? { focused }
    func pid(of element: ElementRef) -> pid_t? { self.element(element).pid }
    func isSecureTextField(_ element: ElementRef) -> Bool { self.element(element).isSecure }

    func selectedText(of element: ElementRef) -> String? {
        readCalls += 1
        return self.element(element).selectedText
    }

    func selectedRange(of element: ElementRef) -> SelectionRange? {
        self.element(element).selectedRange
    }

    func bounds(of range: SelectionRange, in element: ElementRef) -> CGRect? {
        self.element(element).bounds
    }

    func value(of element: ElementRef) -> String? { self.element(element).value }
    func isSelectedTextSettable(_ element: ElementRef) -> Bool { self.element(element).isSettable }

    func setSelectedRange(_ range: SelectionRange, of element: ElementRef) -> Bool {
        setCalls.append(.range(range))
        self.element(element).selectedRange = range
        return true
    }

    func setSelectedText(_ text: String, of element: ElementRef) -> Bool {
        setCalls.append(.text(text))
        switch setBehaviour {
        case .fails:
            return false
        case .acceptsButIgnores:
            return true
        case .applies:
            let fake = self.element(element)
            let range = fake.selectedRange ?? SelectionRange(location: 0, length: 0)
            var units = Array((fake.value ?? "").utf16)
            let start = min(range.location, units.count)
            let end = min(range.location + range.length, units.count)
            units.replaceSubrange(start..<end, with: Array(text.utf16))
            if fake.value != nil { fake.value = String(decoding: units, as: UTF16.self) }
            fake.selectedText = text
            fake.selectedRange = SelectionRange(location: range.location, length: text.utf16.count)
            return true
        }
    }
}

@MainActor
final class FakePasteboard: PasteboardClient {
    static let textType = "public.utf8-plain-text"

    private(set) var items: [[PasteboardSnapshot.Entry]]
    private(set) var changeCount = 1
    var failSetString = false
    private(set) var restoredSnapshots: [PasteboardSnapshot] = []
    private(set) var setStrings: [String] = []
    private(set) var snapshotCalls = 0
    private(set) var stringCalls = 0

    init(items: [[PasteboardSnapshot.Entry]] = []) {
        self.items = items
    }

    /// Simulates another app writing to the pasteboard.
    func externalWrite(_ items: [[PasteboardSnapshot.Entry]]) {
        self.items = items
        changeCount += 1
    }

    func externalWrite(string: String) {
        externalWrite([[.init(type: Self.textType, data: Data(string.utf8))]])
    }

    func snapshot() -> PasteboardSnapshot {
        snapshotCalls += 1
        return PasteboardSnapshot(items: items)
    }

    func restore(_ snapshot: PasteboardSnapshot) {
        restoredSnapshots.append(snapshot)
        items = snapshot.items
        changeCount += 1
    }

    func string() -> String? {
        stringCalls += 1
        for item in items {
            if let entry = item.first(where: { $0.type == Self.textType }) {
                return String(data: entry.data, encoding: .utf8)
            }
        }
        return nil
    }

    func setString(_ string: String) -> Bool {
        setStrings.append(string)
        guard !failSetString else { return false }
        items = [[.init(type: Self.textType, data: Data(string.utf8))]]
        changeCount += 1
        return true
    }
}

@MainActor
final class FakeKeyPoster: KeyEventPoster {
    var secureInput = false
    var postResult = true
    /// Called after a keystroke is recorded, to simulate how the app answers it.
    var onPost: ((SyntheticKeystroke) -> Void)?
    private(set) var posted: [SyntheticKeystroke] = []

    func isSecureInputActive() -> Bool { secureInput }

    func post(_ keystroke: SyntheticKeystroke) -> Bool {
        posted.append(keystroke)
        guard postResult else { return false }
        onPost?(keystroke)
        return true
    }
}

@MainActor
final class FakeApps: ApplicationClient {
    var frontmost: pid_t?
    var running: Set<pid_t> = []
    var activationBringsToFront = true
    private(set) var activated: [pid_t] = []

    func frontmostPID() -> pid_t? { frontmost }
    func isRunning(_ pid: pid_t) -> Bool { running.contains(pid) }

    func describe(_ pid: pid_t) -> SourceApp {
        SourceApp(pid: pid, bundleIdentifier: "com.example.app\(pid)", name: "App \(pid)")
    }

    func activate(_ pid: pid_t) -> Bool {
        activated.append(pid)
        if activationBringsToFront { frontmost = pid }
        return true
    }
}
