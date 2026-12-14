import AppKit

/// The live application client over `NSWorkspace` and `NSRunningApplication`.
@MainActor
public final class SystemApplications: ApplicationClient {
    public init() {}

    public func frontmostPID() -> pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    public func isRunning(_ pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        return !app.isTerminated
    }

    public func describe(_ pid: pid_t) -> SourceApp {
        let app = NSRunningApplication(processIdentifier: pid)
        return SourceApp(
            pid: pid, bundleIdentifier: app?.bundleIdentifier, name: app?.localizedName)
    }

    public func activate(_ pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        return app.activate(options: [])
    }
}
