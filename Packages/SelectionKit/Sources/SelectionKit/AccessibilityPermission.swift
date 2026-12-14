import AppKit
import ApplicationServices

/// The Accessibility permission: reading it, asking for it, and observing it change.
@MainActor
public final class AccessibilityPermission {
    private static let promptOptionKey = "AXTrustedCheckOptionPrompt"
    private static let notificationName = Notification.Name("com.apple.accessibility.api")
    private static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

    private let check: @MainActor () -> Bool
    private var onChange: (@MainActor (Bool) -> Void)?
    private var pollTask: Task<Void, Never>?
    private var delayedRefresh: Task<Void, Never>?
    private var notificationObserver: NSObjectProtocol?

    /// The last known state.
    public private(set) var isTrusted: Bool

    /// Whether this process is trusted. Never prompts.
    public static func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    /// Shows the system prompt asking the user to grant Accessibility. Returns the trust state
    /// at the time of the call.
    @discardableResult
    public static func requestAccess() -> Bool {
        let options = [promptOptionKey: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Opens System Settings > Privacy & Security > Accessibility.
    public static func openSystemSettings() {
        guard let settingsURL else { return }
        NSWorkspace.shared.open(settingsURL)
    }

    public init(check: @escaping @MainActor () -> Bool = { AXIsProcessTrusted() }) {
        self.check = check
        self.isTrusted = check()
    }

    isolated deinit {
        stopObserving()
    }

    /// Starts observing; `onChange` is called with the new state each time it changes (not on
    /// start). Starting again replaces the handler.
    public func startObserving(
        pollInterval: Duration = .seconds(1),
        onChange: @escaping @MainActor (Bool) -> Void
    ) {
        stopObserving()
        self.onChange = onChange
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: pollInterval)
                guard !Task.isCancelled else { return }
                self?.refresh()
            }
        }
        notificationObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.notificationName, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleDelayedRefresh()
            }
        }
    }

    public func stopObserving() {
        pollTask?.cancel()
        pollTask = nil
        delayedRefresh?.cancel()
        delayedRefresh = nil
        if let notificationObserver {
            DistributedNotificationCenter.default().removeObserver(notificationObserver)
        }
        notificationObserver = nil
        onChange = nil
    }

    /// Re-reads the state now and calls `onChange` if it differs.
    public func refresh() {
        let current = check()
        guard current != isTrusted else { return }
        isTrusted = current
        onChange?(current)
    }

    /// The trust database updates slightly after the notification, so look a moment later.
    private func scheduleDelayedRefresh() {
        delayedRefresh?.cancel()
        delayedRefresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }
}
