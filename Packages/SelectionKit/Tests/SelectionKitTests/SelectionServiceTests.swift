import AppKit
import Testing

@testable import SelectionKit

@MainActor
private struct Harness {
    let ax = FakeAccessibility()
    let pasteboard: FakePasteboard
    let keys = FakeKeyPoster()
    let apps = FakeApps()
    let service: SelectionService
    let fake = FakeElement()
    let element: ElementRef
    static let pid: pid_t = 100

    init(items: [[PasteboardSnapshot.Entry]] = Harness.userItems) {
        pasteboard = FakePasteboard(items: items)
        service = SelectionService(
            accessibility: ax, pasteboard: pasteboard, keys: keys, apps: apps,
            configuration: SelectionConfiguration(
                copyTimeout: .milliseconds(50), pollInterval: .milliseconds(5),
                pasteSettleDelay: .milliseconds(5), activationTimeout: .milliseconds(50)
            )
        )
        element = ElementRef(fake)
        ax.focused = element
        apps.frontmost = Self.pid
        apps.running = [Self.pid]
    }

    static let userItems: [[PasteboardSnapshot.Entry]] = [
        [
            .init(type: "public.utf8-plain-text", data: Data("user text".utf8)),
            .init(type: "public.rtf", data: Data("{\\rtf1 user}".utf8)),
        ],
        [
            .init(type: "public.png", data: Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0xFF])),
            .init(type: "com.example.custom", data: Data([1, 2, 3, 4])),
        ],
    ]

    /// An AX-readable selection of `text` at `range` inside `value`.
    func select(_ text: String, in value: String, at range: SelectionRange) {
        fake.selectedText = text
        fake.value = value
        fake.selectedRange = range
    }

    func axCapture(
        text: String = "hello",
        range: SelectionRange? = SelectionRange(location: 6, length: 5)
    ) -> Capture {
        Capture(
            text: text, source: apps.describe(Self.pid), element: element,
            selectedRange: range, bounds: nil, method: .accessibility
        )
    }

    func capture() async -> Result<Capture, CaptureError> {
        do { return .success(try await service.capture()) } catch { return .failure(error) }
    }

    func replace(
        _ capture: Capture, with text: String
    ) async -> Result<ReplaceMethod, ReplaceError> {
        do { return .success(try await service.replace(capture, with: text)) } catch {
            return .failure(error)
        }
    }
}

@MainActor
@Suite struct CaptureTests {
    @Test func capturesThroughAccessibility() async {
        let h = Harness()
        h.select("hello", in: "say hello there", at: SelectionRange(location: 4, length: 5))
        h.fake.bounds = CGRect(x: 10, y: 20, width: 30, height: 40)
        let before = h.pasteboard.items
        let count = h.pasteboard.changeCount

        let result = await h.capture()

        #expect(
            result
                == .success(
                    Capture(
                        text: "hello", source: h.apps.describe(Harness.pid), element: h.element,
                        selectedRange: SelectionRange(location: 4, length: 5),
                        bounds: CGRect(x: 10, y: 20, width: 30, height: 40), method: .accessibility
                    )))
        #expect(h.keys.posted.isEmpty)
        #expect(h.pasteboard.snapshotCalls == 0)
        #expect(h.pasteboard.items == before)
        #expect(h.pasteboard.changeCount == count)
    }

    @Test(arguments: [nil, ""] as [String?])
    func fallsBackToCopyWhenAccessibilityGivesNothing(axText: String?) async {
        let h = Harness()
        h.fake.selectedText = axText
        h.fake.selectedRange = SelectionRange(location: 2, length: 4)
        let before = h.pasteboard.items
        h.keys.onPost = { [pb = h.pasteboard] key in
            if key == .copy { pb.externalWrite(string: "copied") }
        }

        let result = await h.capture()

        guard case .success(let capture) = result else {
            Issue.record("expected success, got \(result)")
            return
        }
        #expect(capture.method == .copyFallback)
        #expect(capture.text == "copied")
        #expect(capture.element == h.element)
        #expect(capture.selectedRange == SelectionRange(location: 2, length: 4))
        #expect(h.keys.posted == [.copy])
        #expect(h.pasteboard.items == before)
    }

    @Test func whitespaceOnlySelectionIsText() async {
        let h = Harness()
        h.select("  ", in: "a  b", at: SelectionRange(location: 1, length: 2))
        let result = await h.capture()
        #expect((try? result.get().text) == "  ")
        #expect(h.keys.posted.isEmpty)
    }

    @Test func copyWithoutElementUsesFrontmostApp() async {
        let h = Harness()
        h.ax.focused = nil
        h.keys.onPost = { [pb = h.pasteboard] _ in pb.externalWrite(string: "copied") }

        let result = await h.capture()

        guard case .success(let capture) = result else {
            Issue.record("expected success, got \(result)")
            return
        }
        #expect(capture.element == nil)
        #expect(capture.selectedRange == nil)
        #expect(capture.bounds == nil)
        #expect(capture.source.pid == Harness.pid)
        #expect(capture.method == .copyFallback)
    }

    @Test func restoresMultiItemPasteboardAfterCopy() async {
        let h = Harness()
        let before = h.pasteboard.items
        h.keys.onPost = { [pb = h.pasteboard] _ in pb.externalWrite(string: "copied") }

        let result = await h.capture()

        #expect((try? result.get().text) == "copied")
        #expect(h.pasteboard.items == before)
        #expect(h.pasteboard.restoredSnapshots == [PasteboardSnapshot(items: before)])
    }

    @Test func restoresPasteboardEvenWhenCopyGaveNoString() async {
        let h = Harness()
        let before = h.pasteboard.items
        h.keys.onPost = { [pb = h.pasteboard] _ in
            pb.externalWrite([[.init(type: "public.png", data: Data([9]))]])
        }

        let result = await h.capture()

        #expect(result == .failure(.nothingSelected))
        #expect(h.pasteboard.items == before)
        #expect(h.pasteboard.restoredSnapshots.count == 1)
    }

    @Test func nothingSelectedLeavesPasteboardUntouched() async {
        let h = Harness()
        let before = h.pasteboard.items
        let count = h.pasteboard.changeCount
        let clock = ContinuousClock()
        let start = clock.now

        let result = await h.capture()
        let elapsed = clock.now - start

        #expect(result == .failure(.nothingSelected))
        #expect(elapsed >= .milliseconds(45))
        #expect(h.keys.posted == [.copy])
        #expect(h.pasteboard.items == before)
        #expect(h.pasteboard.changeCount == count)
        #expect(h.pasteboard.restoredSnapshots.isEmpty)
        #expect(h.pasteboard.setStrings.isEmpty)
    }

    @Test func noElementAndNothingCopiedIsNoFocusedElement() async {
        let h = Harness()
        h.ax.focused = nil
        let count = h.pasteboard.changeCount

        let result = await h.capture()

        #expect(result == .failure(.noFocusedElement))
        #expect(h.pasteboard.changeCount == count)
        #expect(h.pasteboard.restoredSnapshots.isEmpty)
    }

    @Test func noElementAndNoFrontmostAppIsNoFocusedElement() async {
        let h = Harness()
        h.ax.focused = nil
        h.apps.frontmost = nil

        let result = await h.capture()

        #expect(result == .failure(.noFocusedElement))
        #expect(h.keys.posted.isEmpty)
    }

    @Test func postFailureCountsAsNothingCopied() async {
        let h = Harness()
        h.keys.postResult = false
        let result = await h.capture()
        #expect(result == .failure(.nothingSelected))
        #expect(h.pasteboard.restoredSnapshots.isEmpty)
    }

    @Test func refusesSecureElementOnAccessibilityPath() async {
        let h = Harness()
        h.select("hunter2", in: "hunter2", at: SelectionRange(location: 0, length: 7))
        h.fake.isSecure = true

        let result = await h.capture()

        #expect(result == .failure(.secureField))
        #expect(h.keys.posted.isEmpty)
        #expect(h.ax.readCalls == 0)
        #expect(h.pasteboard.snapshotCalls == 0)
        #expect(h.pasteboard.stringCalls == 0)
    }

    @Test func refusesSecureInputOnFallbackPath() async {
        let h = Harness()
        let before = h.pasteboard.items
        let count = h.pasteboard.changeCount
        h.fake.selectedText = nil
        h.keys.secureInput = true

        let result = await h.capture()

        #expect(result == .failure(.secureInputActive))
        #expect(h.keys.posted.isEmpty)
        #expect(h.pasteboard.snapshotCalls == 0)
        #expect(h.pasteboard.stringCalls == 0)
        #expect(h.pasteboard.items == before)
        #expect(h.pasteboard.changeCount == count)
        #expect(h.pasteboard.restoredSnapshots.isEmpty)
    }

    @Test func secureInputDoesNotBlockAccessibilityCapture() async {
        let h = Harness()
        h.keys.secureInput = true
        h.select("hello", in: "say hello there", at: SelectionRange(location: 4, length: 5))

        let result = await h.capture()

        #expect((try? result.get().method) == .accessibility)
        #expect((try? result.get().text) == "hello")
        #expect(h.keys.posted.isEmpty)
    }

    @Test func notTrustedTouchesNothing() async {
        let h = Harness()
        h.ax.trusted = false
        h.select("hello", in: "hello", at: SelectionRange(location: 0, length: 5))

        let result = await h.capture()

        #expect(result == .failure(.notTrusted))
        #expect(h.keys.posted.isEmpty)
        #expect(h.ax.readCalls == 0)
        #expect(h.pasteboard.snapshotCalls == 0)
    }
}

@MainActor
@Suite struct ReplaceTests {
    @Test func replacesThroughAccessibilityAndConfirms() async {
        let h = Harness()
        h.select("hello", in: "say hello there", at: SelectionRange(location: 4, length: 5))
        let capture = h.axCapture(text: "hello", range: SelectionRange(location: 4, length: 5))

        let result = await h.replace(capture, with: "goodbye")

        #expect(result == .success(.accessibility))
        #expect(
            h.ax.setCalls == [
                .range(SelectionRange(location: 4, length: 5)), .text("goodbye"),
            ])
        #expect(h.fake.value == "say goodbye there")
        #expect(h.keys.posted.isEmpty)
        #expect(h.pasteboard.snapshotCalls == 0)
    }

    @Test func confirmsByValueContainsWhenRangeUnknown() async {
        let h = Harness()
        h.select("hello", in: "say hello there", at: SelectionRange(location: 4, length: 5))
        let capture = h.axCapture(text: "hello", range: nil)
        h.fake.selectedRange = SelectionRange(location: 4, length: 5)

        let result = await h.replace(capture, with: "goodbye")

        #expect(result == .success(.accessibility))
        #expect(h.ax.setCalls == [.text("goodbye")])
    }

    @Test func confirmsBySelectionChangeWhenValueUnreadable() async {
        let h = Harness()
        h.select("hello", in: "say hello there", at: SelectionRange(location: 4, length: 5))
        let capture = h.axCapture(text: "hello", range: SelectionRange(location: 4, length: 5))
        h.fake.value = nil
        h.ax.setBehaviour = .applies

        let result = await h.replace(capture, with: "goodbye")

        #expect(result == .success(.accessibility))
        #expect(h.keys.posted.isEmpty)
    }

    @Test func unreadableValueAndUnchangedSelectionFallsBack() async {
        let h = Harness()
        h.select("hello", in: "say hello there", at: SelectionRange(location: 4, length: 5))
        h.fake.value = nil
        h.ax.setBehaviour = .acceptsButIgnores
        let capture = h.axCapture(text: "hello", range: SelectionRange(location: 4, length: 5))

        let result = await h.replace(capture, with: "goodbye")

        #expect(result == .success(.pasteFallback))
    }

    @Test func acceptedButIgnoredFallsBackToPaste() async {
        let h = Harness()
        let before = h.pasteboard.items
        h.select("hello", in: "say hello there", at: SelectionRange(location: 4, length: 5))
        h.ax.setBehaviour = .acceptsButIgnores
        let capture = h.axCapture(text: "hello", range: SelectionRange(location: 4, length: 5))

        let result = await h.replace(capture, with: "goodbye")

        #expect(result == .success(.pasteFallback))
        #expect(h.keys.posted == [.paste])
        #expect(h.pasteboard.setStrings == ["goodbye"])
        #expect(h.pasteboard.items == before)
    }

    @Test func setReturningFalseFallsBackToPaste() async {
        let h = Harness()
        let before = h.pasteboard.items
        h.select("hello", in: "say hello there", at: SelectionRange(location: 4, length: 5))
        h.ax.setBehaviour = .fails
        let capture = h.axCapture(text: "hello", range: SelectionRange(location: 4, length: 5))

        let result = await h.replace(capture, with: "goodbye")

        #expect(result == .success(.pasteFallback))
        #expect(h.keys.posted == [.paste])
        #expect(h.pasteboard.items == before)
    }

    @Test func unsettableElementPastes() async {
        let h = Harness()
        h.fake.isSettable = false
        let capture = h.axCapture()

        let result = await h.replace(capture, with: "x")

        #expect(result == .success(.pasteFallback))
        #expect(h.ax.setCalls.isEmpty)
    }

    @Test func captureWithoutElementPastes() async {
        let h = Harness()
        let capture = Capture(
            text: "hello", source: h.apps.describe(Harness.pid), element: nil,
            selectedRange: nil, bounds: nil, method: .copyFallback
        )

        let result = await h.replace(capture, with: "x")

        #expect(result == .success(.pasteFallback))
        #expect(h.keys.posted == [.paste])
    }

    @Test func pasteFallbackRestoresMultiItemPasteboard() async {
        let h = Harness()
        let before = h.pasteboard.items
        h.ax.setBehaviour = .fails

        let result = await h.replace(h.axCapture(), with: "new")

        #expect(result == .success(.pasteFallback))
        #expect(h.pasteboard.items == before)
        #expect(h.pasteboard.restoredSnapshots == [PasteboardSnapshot(items: before)])
    }

    @Test func notTrustedPostsNothing() async {
        let h = Harness()
        h.ax.trusted = false

        let result = await h.replace(h.axCapture(), with: "x")

        #expect(result == .failure(.notTrusted))
        #expect(h.keys.posted.isEmpty)
        #expect(h.ax.setCalls.isEmpty)
        #expect(h.pasteboard.setStrings.isEmpty)
    }

    @Test func sourceAppGone() async {
        let h = Harness()
        h.apps.running = []

        let result = await h.replace(h.axCapture(), with: "x")

        #expect(result == .failure(.sourceAppGone))
        #expect(h.keys.posted.isEmpty)
        #expect(h.apps.activated.isEmpty)
        #expect(h.ax.setCalls.isEmpty)
    }

    @Test func activatesSourceAppThenProceeds() async {
        let h = Harness()
        h.apps.frontmost = 999
        h.select("hello", in: "say hello there", at: SelectionRange(location: 4, length: 5))

        let result = await h.replace(
            h.axCapture(text: "hello", range: SelectionRange(location: 4, length: 5)), with: "bye"
        )

        #expect(result == .success(.accessibility))
        #expect(h.apps.activated == [Harness.pid])
        #expect(h.apps.frontmost == Harness.pid)
    }

    @Test func activationNeverTaking() async {
        let h = Harness()
        h.apps.frontmost = 999
        h.apps.activationBringsToFront = false

        let result = await h.replace(h.axCapture(), with: "x")

        #expect(result == .failure(.sourceAppNotFrontmost))
        #expect(h.apps.activated == [Harness.pid])
        #expect(h.keys.posted.isEmpty)
        #expect(h.ax.setCalls.isEmpty)
    }

    @Test func pasteFailsWhenSetStringFails() async {
        let h = Harness()
        let before = h.pasteboard.items
        h.ax.setBehaviour = .fails
        h.pasteboard.failSetString = true

        let result = await h.replace(h.axCapture(), with: "x")

        #expect(result == .failure(.pasteFailed))
        #expect(h.keys.posted.isEmpty)
        #expect(h.pasteboard.items == before)
        #expect(h.pasteboard.restoredSnapshots.count == 1)
    }

    @Test func pasteFailsWhenPostFails() async {
        let h = Harness()
        let before = h.pasteboard.items
        h.ax.setBehaviour = .fails
        h.keys.postResult = false

        let result = await h.replace(h.axCapture(), with: "x")

        #expect(result == .failure(.pasteFailed))
        #expect(h.pasteboard.items == before)
        #expect(h.pasteboard.restoredSnapshots.count == 1)
    }

    @Test func secureElementRefusedOnReplace() async {
        let h = Harness()
        h.fake.isSecure = true

        let result = await h.replace(h.axCapture(), with: "x")

        #expect(result == .failure(.secureField))
        #expect(h.keys.posted.isEmpty)
        #expect(h.ax.setCalls.isEmpty)
        #expect(h.pasteboard.setStrings.isEmpty)
    }

    @Test func secureInputRefusesPasteFallbackOnly() async {
        let h = Harness()
        let before = h.pasteboard.items
        let count = h.pasteboard.changeCount
        h.keys.secureInput = true
        h.select("hello", in: "say hello there", at: SelectionRange(location: 4, length: 5))
        h.ax.setBehaviour = .acceptsButIgnores

        let result = await h.replace(
            h.axCapture(text: "hello", range: SelectionRange(location: 4, length: 5)), with: "x"
        )

        #expect(result == .failure(.secureInputActive))
        #expect(h.keys.posted.isEmpty)
        #expect(h.pasteboard.setStrings.isEmpty)
        #expect(h.pasteboard.snapshotCalls == 0)
        #expect(h.pasteboard.items == before)
        #expect(h.pasteboard.changeCount == count)
        #expect(h.pasteboard.restoredSnapshots.isEmpty)
    }

    @Test func secureInputDoesNotBlockAccessibilityReplace() async {
        let h = Harness()
        h.keys.secureInput = true
        h.select("hello", in: "say hello there", at: SelectionRange(location: 4, length: 5))

        let result = await h.replace(
            h.axCapture(text: "hello", range: SelectionRange(location: 4, length: 5)), with: "bye"
        )

        #expect(result == .success(.accessibility))
        #expect(h.keys.posted.isEmpty)
    }

    @Test func copyFallbackCaptureIsPastedNeverSetThroughAccessibility() async {
        let h = Harness()
        let before = h.pasteboard.items
        h.select("hello", in: "say hello there", at: SelectionRange(location: 4, length: 5))
        h.fake.value = nil
        h.ax.setBehaviour = .applies
        let capture = Capture(
            text: "hello", source: h.apps.describe(Harness.pid), element: h.element,
            selectedRange: SelectionRange(location: 4, length: 5), bounds: nil,
            method: .copyFallback
        )

        let result = await h.replace(capture, with: "bye")

        #expect(result == .success(.pasteFallback))
        #expect(h.ax.setCalls.isEmpty)
        #expect(h.keys.posted == [.paste])
        #expect(h.pasteboard.items == before)
    }
}
