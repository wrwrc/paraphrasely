import ApplicationServices
import Observation
import SelectionKit

/// The Accessibility permission as the views see it: a flag that updates by itself.
@MainActor @Observable
public final class AccessibilityStatus {
    /// Whether the app may use the Accessibility API right now.
    public private(set) var isTrusted: Bool

    @ObservationIgnored private let permission: AccessibilityPermission

    /// `check` reads the permission; it must never prompt.
    public init(check: @escaping @MainActor () -> Bool = { AXIsProcessTrusted() }) {
        permission = AccessibilityPermission(check: check)
        isTrusted = permission.isTrusted
    }

    /// Starts watching for the permission to change; `isTrusted` follows.
    public func startObserving() {
        permission.refresh()
        isTrusted = permission.isTrusted
        permission.startObserving { [weak self] trusted in
            self?.isTrusted = trusted
        }
    }

    public func stopObserving() {
        permission.stopObserving()
    }

    /// Shows the system prompt and opens System Settings at the Accessibility list.
    public func requestAccess() {
        AccessibilityPermission.requestAccess()
        AccessibilityPermission.openSystemSettings()
    }

    /// Opens System Settings at the Accessibility list, without any prompt.
    public func openSettings() {
        AccessibilityPermission.openSystemSettings()
    }
}
