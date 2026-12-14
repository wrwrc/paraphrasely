import Testing

@testable import SelectionKit

@MainActor
@Suite struct AccessibilityPermissionTests {
    final class Box {
        var trusted: Bool
        init(_ trusted: Bool) { self.trusted = trusted }
    }

    @Test func refreshReportsFalseToTrueOnce() {
        let box = Box(false)
        let permission = AccessibilityPermission(check: { box.trusted })
        var changes: [Bool] = []
        permission.startObserving(pollInterval: .seconds(3600)) { changes.append($0) }
        defer { permission.stopObserving() }
        #expect(permission.isTrusted == false)

        box.trusted = true
        permission.refresh()
        permission.refresh()
        #expect(changes == [true])
        #expect(permission.isTrusted == true)
    }

    @Test func refreshWithoutChangeDoesNotCallBack() {
        let box = Box(true)
        let permission = AccessibilityPermission(check: { box.trusted })
        var calls = 0
        permission.startObserving(pollInterval: .seconds(3600)) { _ in calls += 1 }
        defer { permission.stopObserving() }
        permission.refresh()
        #expect(calls == 0)
        #expect(permission.isTrusted == true)
    }

    @Test func reportsRevocation() {
        let box = Box(true)
        let permission = AccessibilityPermission(check: { box.trusted })
        var changes: [Bool] = []
        permission.startObserving(pollInterval: .seconds(3600)) { changes.append($0) }
        defer { permission.stopObserving() }
        box.trusted = false
        permission.refresh()
        #expect(changes == [false])
    }

    @Test func noCallbacksAfterStop() {
        let box = Box(false)
        let permission = AccessibilityPermission(check: { box.trusted })
        var calls = 0
        permission.startObserving(pollInterval: .seconds(3600)) { _ in calls += 1 }
        permission.stopObserving()
        box.trusted = true
        permission.refresh()
        #expect(calls == 0)
        #expect(permission.isTrusted == true)
    }
}
