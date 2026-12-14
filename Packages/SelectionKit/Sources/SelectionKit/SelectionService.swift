import CoreGraphics
import Foundation

/// Reads the selected text of the front app and puts replacement text back in its place.
///
/// Capture prefers the Accessibility API and falls back to a synthetic ⌘C, restoring the user's
/// pasteboard afterwards. Replace prefers setting the selected text through Accessibility,
/// verifies that the app applied it, and otherwise falls back to a synthetic ⌘V, again restoring
/// the pasteboard. Only an Accessibility capture is replaced through Accessibility; a ⌘C capture
/// is replaced by ⌘V. A password field is refused before anything is read or written. Secure
/// event input is system-wide, so it only blocks the keystroke fallbacks, never the
/// Accessibility paths. Both methods run on the main actor and suspend while they wait for the
/// system.
@MainActor
public final class SelectionService {
    /// The timings this service waits with.
    public let configuration: SelectionConfiguration

    private let accessibility: any AccessibilityClient
    private let pasteboard: any PasteboardClient
    private let keys: any KeyEventPoster
    private let apps: any ApplicationClient
    private let clock = ContinuousClock()

    public init(
        accessibility: any AccessibilityClient,
        pasteboard: any PasteboardClient,
        keys: any KeyEventPoster,
        apps: any ApplicationClient,
        configuration: SelectionConfiguration = SelectionConfiguration()
    ) {
        self.accessibility = accessibility
        self.pasteboard = pasteboard
        self.keys = keys
        self.apps = apps
        self.configuration = configuration
    }

    /// Captures the selected text of the front app: through Accessibility when the focused
    /// element exposes it, otherwise through ⌘C with the pasteboard restored afterwards.
    public func capture() async throws(CaptureError) -> Capture {
        guard accessibility.isTrusted() else { throw .notTrusted }

        let element = accessibility.focusedElement()
        let pid: pid_t?
        if let element {
            pid = accessibility.pid(of: element) ?? apps.frontmostPID()
        } else {
            pid = apps.frontmostPID()
        }
        guard let pid else { throw .noFocusedElement }
        let source = apps.describe(pid)

        if let element, accessibility.isSecureTextField(element) { throw .secureField }

        if let element,
            let text = accessibility.selectedText(of: element), !text.isEmpty
        {
            return makeCapture(text: text, source: source, element: element, method: .accessibility)
        }

        if keys.isSecureInputActive() { throw .secureInputActive }
        if let text = await copySelection(), !text.isEmpty {
            return makeCapture(text: text, source: source, element: element, method: .copyFallback)
        }
        throw element == nil ? .noFocusedElement : .nothingSelected
    }

    /// Puts `text` in place of the captured selection: through Accessibility when the app
    /// applies it (confirmed by reading it back), otherwise by pasting with ⌘V and restoring the
    /// pasteboard afterwards. Brings the source app to the front first.
    public func replace(
        _ capture: Capture, with text: String
    ) async throws(ReplaceError) -> ReplaceMethod {
        guard accessibility.isTrusted() else { throw .notTrusted }

        let pid = capture.source.pid
        guard apps.isRunning(pid) else { throw .sourceAppGone }

        if apps.frontmostPID() != pid {
            _ = apps.activate(pid)
            let deadline = clock.now + configuration.activationTimeout
            while apps.frontmostPID() != pid {
                guard clock.now < deadline else { throw .sourceAppNotFrontmost }
                try? await Task.sleep(for: configuration.pollInterval)
            }
        }

        if let element = capture.element, accessibility.isSecureTextField(element) {
            throw .secureField
        }

        if capture.method == .accessibility,
            let element = capture.element,
            accessibility.isSelectedTextSettable(element),
            replaceThroughAccessibility(capture, element: element, text: text)
        {
            return .accessibility
        }

        if keys.isSecureInputActive() { throw .secureInputActive }
        let snapshot = pasteboard.snapshot()
        guard pasteboard.setString(text) else {
            pasteboard.restore(snapshot)
            throw .pasteFailed
        }
        guard keys.post(.paste) else {
            pasteboard.restore(snapshot)
            throw .pasteFailed
        }
        try? await Task.sleep(for: configuration.pasteSettleDelay)
        pasteboard.restore(snapshot)
        return .pasteFallback
    }

    // MARK: - Capture helpers

    private func makeCapture(
        text: String, source: SourceApp, element: ElementRef?, method: CaptureMethod
    ) -> Capture {
        var range: SelectionRange?
        var bounds: CGRect?
        if let element {
            range = accessibility.selectedRange(of: element)
            if let range {
                bounds = accessibility.bounds(of: range, in: element)
            }
        }
        return Capture(
            text: text, source: source, element: element,
            selectedRange: range, bounds: bounds, method: method
        )
    }

    /// Posts ⌘C and returns what it copied. Restores the pasteboard only if it changed.
    private func copySelection() async -> String? {
        let snapshot = pasteboard.snapshot()
        let before = pasteboard.changeCount
        guard keys.post(.copy) else { return nil }

        let deadline = clock.now + configuration.copyTimeout
        while pasteboard.changeCount == before {
            guard clock.now < deadline else { return nil }
            try? await Task.sleep(for: configuration.pollInterval)
        }
        let copied = pasteboard.string()
        pasteboard.restore(snapshot)
        return copied
    }

    // MARK: - Replace helpers

    /// Sets the selected text and reports whether the app visibly applied it.
    private func replaceThroughAccessibility(
        _ capture: Capture, element: ElementRef, text: String
    ) -> Bool {
        if let range = capture.selectedRange {
            accessibility.setSelectedRange(range, of: element)
        }
        guard accessibility.setSelectedText(text, of: element) else { return false }

        if let value = accessibility.value(of: element) {
            if let range = capture.selectedRange {
                let units = Array(value.utf16)
                let end = range.location + text.utf16.count
                guard range.location >= 0, end <= units.count else { return false }
                let slice = String(decoding: units[range.location..<end], as: UTF16.self)
                return slice == text
            }
            return value.contains(text)
        }
        return accessibility.selectedText(of: element) != capture.text
    }
}
