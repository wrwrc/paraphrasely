import AppKit
import ApplicationServices

/// The live Accessibility client over `AXUIElement`.
@MainActor
public final class SystemAccessibility: AccessibilityClient {
    /// How long a call into another app may block before it fails.
    private static let messagingTimeout: Float = 0.5

    private let systemWide: AXUIElement

    public init() {
        systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, Self.messagingTimeout)
    }

    public func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    public func focusedElement() -> ElementRef? {
        guard let value = copyAttribute(kAXFocusedUIElementAttribute, of: systemWide),
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
        return ElementRef(element)
    }

    public func pid(of element: ElementRef) -> pid_t? {
        guard let element = axElement(element) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return nil }
        return pid
    }

    public func isSecureTextField(_ element: ElementRef) -> Bool {
        guard let element = axElement(element) else { return false }
        let secure = kAXSecureTextFieldSubrole as String
        return [kAXRoleAttribute, kAXSubroleAttribute].contains { attribute in
            (copyAttribute(attribute, of: element) as? String) == secure
        }
    }

    public func selectedText(of element: ElementRef) -> String? {
        guard let element = axElement(element) else { return nil }
        return copyAttribute(kAXSelectedTextAttribute, of: element) as? String
    }

    public func selectedRange(of element: ElementRef) -> SelectionRange? {
        guard let element = axElement(element),
              let value = copyAttribute(kAXSelectedTextRangeAttribute, of: element),
              let range = cfRange(from: value)
        else { return nil }
        return SelectionRange(location: range.location, length: range.length)
    }

    public func bounds(of range: SelectionRange, in element: ElementRef) -> CGRect? {
        guard let element = axElement(element),
              let parameter = axValue(from: range)
        else { return nil }
        var result: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(
            element, kAXBoundsForRangeParameterizedAttribute as CFString, parameter, &result)
        guard error == .success, let result,
              CFGetTypeID(result) == AXValueGetTypeID()
        else { return nil }
        let value = result as! AXValue
        var rect = CGRect.zero
        guard AXValueGetType(value) == .cgRect, AXValueGetValue(value, .cgRect, &rect),
              !rect.isEmpty, !rect.isNull, !rect.isInfinite
        else { return nil }
        return Self.appKitRect(fromAXRect: rect, primaryHeight: primaryScreenHeight())
    }

    public func value(of element: ElementRef) -> String? {
        guard let element = axElement(element) else { return nil }
        return copyAttribute(kAXValueAttribute, of: element) as? String
    }

    public func isSelectedTextSettable(_ element: ElementRef) -> Bool {
        guard let element = axElement(element) else { return false }
        var settable: DarwinBoolean = false
        let error = AXUIElementIsAttributeSettable(
            element, kAXSelectedTextAttribute as CFString, &settable)
        return error == .success && settable.boolValue
    }

    @discardableResult
    public func setSelectedRange(_ range: SelectionRange, of element: ElementRef) -> Bool {
        guard let element = axElement(element), let value = axValue(from: range) else {
            return false
        }
        return AXUIElementSetAttributeValue(
            element, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    public func setSelectedText(_ text: String, of element: ElementRef) -> Bool {
        guard let element = axElement(element) else { return false }
        return AXUIElementSetAttributeValue(
            element, kAXSelectedTextAttribute as CFString, text as CFString) == .success
    }

    // MARK: - Coordinates

    /// Converts a rect with a top-left origin on the primary screen to AppKit global coordinates.
    nonisolated static func appKitRect(fromAXRect rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x, y: primaryHeight - rect.origin.y - rect.height,
            width: rect.width, height: rect.height)
    }

    private func primaryScreenHeight() -> CGFloat {
        NSScreen.screens.first?.frame.height ?? 0
    }

    // MARK: - CF plumbing

    private func axElement(_ ref: ElementRef) -> AXUIElement? {
        let object: CFTypeRef = ref.raw
        guard CFGetTypeID(object) == AXUIElementGetTypeID() else { return nil }
        let element = object as! AXUIElement
        AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
        return element
    }

    private func copyAttribute(_ attribute: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return error == .success ? value : nil
    }

    private func cfRange(from value: CFTypeRef) -> CFRange? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = value as! AXValue
        var range = CFRange()
        guard AXValueGetType(axValue) == .cfRange,
              AXValueGetValue(axValue, .cfRange, &range)
        else { return nil }
        return range
    }

    private func axValue(from range: SelectionRange) -> AXValue? {
        var cfRange = CFRange(location: range.location, length: range.length)
        return AXValueCreate(.cfRange, &cfRange)
    }
}
