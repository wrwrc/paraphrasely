import CoreGraphics
import Foundation

/// An opaque handle to an Accessibility element. In the live system it wraps an `AXUIElement`;
/// in tests it wraps any object a fake hands out. Equality is object identity.
public struct ElementRef: @unchecked Sendable, Hashable {
    public let raw: AnyObject

    public init(_ raw: AnyObject) {
        self.raw = raw
    }

    public static func == (lhs: ElementRef, rhs: ElementRef) -> Bool {
        lhs.raw === rhs.raw
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(raw))
    }
}

/// A range of text in UTF-16 code units, as the Accessibility API reports it.
public struct SelectionRange: Sendable, Hashable, Codable {
    public var location: Int
    public var length: Int

    public init(location: Int, length: Int) {
        self.location = location
        self.length = length
    }
}

/// The application a selection was captured from.
public struct SourceApp: Sendable, Hashable {
    public let pid: pid_t
    public let bundleIdentifier: String?
    public let name: String?

    public init(pid: pid_t, bundleIdentifier: String?, name: String?) {
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.name = name
    }
}

/// Which path produced a capture.
public enum CaptureMethod: Sendable, Hashable {
    /// The focused element's selected text, read through the Accessibility API.
    case accessibility
    /// A synthetic ⌘C, read from the pasteboard and then restored.
    case copyFallback
}

/// Which path put the replacement text in place.
public enum ReplaceMethod: Sendable, Hashable {
    /// The selected text was set through the Accessibility API and confirmed.
    case accessibility
    /// The text was put on the pasteboard and a synthetic ⌘V was posted.
    case pasteFallback
}

/// The selected text of the front app, and what is needed to put text back in its place.
public struct Capture: Sendable, Hashable {
    /// The selected text.
    public let text: String
    /// The app the text was selected in.
    public let source: SourceApp
    /// The focused element, when the Accessibility API exposed one.
    public let element: ElementRef?
    /// The selected range within the element's value, when known.
    public let selectedRange: SelectionRange?
    /// The selection's bounds on screen, in AppKit global coordinates (origin at the bottom left
    /// of the primary screen), when the app exposes them.
    public let bounds: CGRect?
    /// Which path produced the capture.
    public let method: CaptureMethod

    public init(
        text: String,
        source: SourceApp,
        element: ElementRef?,
        selectedRange: SelectionRange?,
        bounds: CGRect?,
        method: CaptureMethod
    ) {
        self.text = text
        self.source = source
        self.element = element
        self.selectedRange = selectedRange
        self.bounds = bounds
        self.method = method
    }
}

/// Why a capture failed.
public enum CaptureError: Error, Sendable, Hashable {
    /// This process is not trusted for Accessibility.
    case notTrusted
    /// No app is in front, or it exposes no focused element and ⌘C gave nothing.
    case noFocusedElement
    /// The focused element has no selected text, and ⌘C did not change the pasteboard in time.
    case nothingSelected
    /// The focused element is a password field.
    case secureField
    /// Secure event input is on somewhere in the system, so the keystroke fallback is refused.
    /// Nothing was read.
    case secureInputActive
}

/// Why a replace failed.
public enum ReplaceError: Error, Sendable, Hashable {
    /// This process is not trusted for Accessibility.
    case notTrusted
    /// The app the capture came from is no longer running.
    case sourceAppGone
    /// The source app could not be brought back to the front.
    case sourceAppNotFrontmost
    /// The target is a password field.
    case secureField
    /// Secure event input is on somewhere in the system, so the keystroke fallback is refused.
    /// Nothing was written.
    case secureInputActive
    /// The pasteboard could not be written or the ⌘V keystroke could not be posted.
    case pasteFailed
}

/// Timings of the capture and replace strategy.
public struct SelectionConfiguration: Sendable, Hashable {
    /// How long to wait for the pasteboard change count to move after posting ⌘C.
    public var copyTimeout: Duration
    /// How often to look at the pasteboard change count while waiting.
    public var pollInterval: Duration
    /// How long to wait after posting ⌘V before restoring the user's pasteboard, so the target
    /// app has read it.
    public var pasteSettleDelay: Duration
    /// How long to wait for the source app to come to the front.
    public var activationTimeout: Duration

    public init(
        copyTimeout: Duration = .milliseconds(500),
        pollInterval: Duration = .milliseconds(10),
        pasteSettleDelay: Duration = .milliseconds(250),
        activationTimeout: Duration = .milliseconds(1000)
    ) {
        self.copyTimeout = copyTimeout
        self.pollInterval = pollInterval
        self.pasteSettleDelay = pasteSettleDelay
        self.activationTimeout = activationTimeout
    }
}
