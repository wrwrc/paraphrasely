import CoreGraphics
import Foundation

// The seams between the capture/replace strategy and the system. `SelectionService` talks to the
// system only through these four protocols, so its strategy is tested with fakes and needs no
// Accessibility permission. Each has one live implementation in this package.

/// The Accessibility calls the strategy needs.
@MainActor
public protocol AccessibilityClient: AnyObject {
    /// Whether this process is trusted for Accessibility. Never prompts.
    func isTrusted() -> Bool
    /// The system-wide focused element, if any.
    func focusedElement() -> ElementRef?
    /// The pid of the app that owns the element.
    func pid(of element: ElementRef) -> pid_t?
    /// Whether the element is a password field (role or subrole `AXSecureTextField`).
    func isSecureTextField(_ element: ElementRef) -> Bool
    /// The element's selected text. `nil` when the attribute is missing or unreadable.
    func selectedText(of element: ElementRef) -> String?
    /// The element's selected range, when it exposes one.
    func selectedRange(of element: ElementRef) -> SelectionRange?
    /// The on-screen bounds of a range of the element's text, in AppKit global coordinates.
    func bounds(of range: SelectionRange, in element: ElementRef) -> CGRect?
    /// The element's full text value, when readable.
    func value(of element: ElementRef) -> String?
    /// Whether the element's selected text attribute can be set.
    func isSelectedTextSettable(_ element: ElementRef) -> Bool
    /// Sets the element's selected range. Returns whether the call succeeded.
    @discardableResult
    func setSelectedRange(_ range: SelectionRange, of element: ElementRef) -> Bool
    /// Replaces the element's selected text. Returns whether the call reported success, which
    /// does not mean the app applied it.
    func setSelectedText(_ text: String, of element: ElementRef) -> Bool
}

/// A full copy of a pasteboard's contents: every item, every type, as raw data.
public struct PasteboardSnapshot: Sendable, Hashable {
    public struct Entry: Sendable, Hashable {
        public let type: String
        public let data: Data

        public init(type: String, data: Data) {
            self.type = type
            self.data = data
        }
    }

    /// One array of entries per pasteboard item, in order.
    public let items: [[Entry]]

    public init(items: [[Entry]]) {
        self.items = items
    }
}

/// The pasteboard the fallbacks borrow.
@MainActor
public protocol PasteboardClient: AnyObject {
    /// The pasteboard's change count.
    var changeCount: Int { get }
    /// Every item and every type currently on the pasteboard.
    func snapshot() -> PasteboardSnapshot
    /// Clears the pasteboard and writes the snapshot's items back.
    func restore(_ snapshot: PasteboardSnapshot)
    /// The plain-text string on the pasteboard, if any.
    func string() -> String?
    /// Clears the pasteboard and writes the string. Returns whether the write succeeded.
    func setString(_ string: String) -> Bool
}

/// A keystroke the fallbacks post.
public enum SyntheticKeystroke: Sendable, Hashable {
    case copy
    case paste
}

/// Posts synthetic keystrokes to the front app.
@MainActor
public protocol KeyEventPoster: AnyObject {
    /// Whether secure event input is on (a password field somewhere has focus).
    func isSecureInputActive() -> Bool
    /// Posts the keystroke with exactly the ⌘ modifier, regardless of keys held down.
    /// Returns whether the events were created and posted.
    func post(_ keystroke: SyntheticKeystroke) -> Bool
}

/// Running applications.
@MainActor
public protocol ApplicationClient: AnyObject {
    /// The pid of the frontmost app, if any.
    func frontmostPID() -> pid_t?
    /// Whether an app with this pid is running.
    func isRunning(_ pid: pid_t) -> Bool
    /// The app's bundle identifier and localized name.
    func describe(_ pid: pid_t) -> SourceApp
    /// Asks the app to come to the front. Returns whether the request was accepted; the
    /// caller waits for `frontmostPID()` to match.
    func activate(_ pid: pid_t) -> Bool
}
