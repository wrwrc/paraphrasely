import CoreGraphics
import Foundation
import ParaphraseKit
import SelectionKit
import Testing

@testable import ParaphraselyCore

@MainActor
struct PanelModelTests {
    // MARK: Streaming

    @Test func captureStreamsToDone() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()

        #expect(h.engine.streams.count == 1)
        #expect(h.engine.streams[0].text == "Hello world.")
        #expect(h.engine.streams[0].mode == .rephrase)
        #expect(h.presenter.shownAnchors == [makeCapture().bounds])
        #expect(h.model.state.isVisible)
        #expect(h.model.state.phase == .streaming)
        #expect(!h.model.state.isCapturing)
        #expect(!h.model.state.canReplace)

        h.engine.streams[0].yield("Hi ")
        h.engine.streams[0].yield("there.")
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()

        #expect(h.model.state.result == "Hi there.")
        #expect(h.model.state.phase == .done)
        #expect(h.model.state.original == "Hello world.")
        #expect(h.model.state.canReplace)
        #expect(h.model.state.canCopy)
    }

    @Test func deltasAppearWhileStreaming() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.engine.streams[0].yield("Hi")
        await eventually { h.model.state.result == "Hi" }
        #expect(h.model.state.result == "Hi")
        #expect(h.model.state.phase == .streaming)
        #expect(!h.model.state.canCopy)
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
    }

    @Test func modeChangeCancelsAndRestarts() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.engine.streams[0].yield("old")
        let oldTask = h.model.activeTask

        h.model.selectMode(.formal)
        await oldTask?.value

        #expect(h.engine.streams.count == 2)
        #expect(h.engine.streams[1].text == "Hello world.")
        #expect(h.engine.streams[1].mode == .formal)
        #expect(h.engine.streams[0].wasCancelled)
        #expect(h.model.state.mode == .formal)
        #expect(h.model.state.result == "")

        h.engine.streams[0].yield("late")
        h.engine.streams[0].fail(ParaphraseError.requestFailed(status: 500, message: "late"))
        h.engine.streams[1].yield("new")
        h.engine.streams[1].finish()
        await h.model.waitUntilIdle()

        #expect(h.model.state.result == "new")
        #expect(h.model.state.phase == .done)
    }

    @Test func tryAgainResendsSameTextAndMode() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.model.selectMode(.casual)
        h.engine.streams[1].yield("Yo.")
        h.engine.streams[1].finish()
        await h.model.waitUntilIdle()
        #expect(h.model.state.canTryAgain)

        h.model.tryAgain()
        #expect(h.engine.streams.count == 3)
        #expect(h.engine.streams[2].text == "Hello world.")
        #expect(h.engine.streams[2].mode == .casual)
        #expect(h.model.state.result == "")
        #expect(h.model.state.phase == .streaming)
        h.engine.streams[2].yield("Hey.")
        h.engine.streams[2].finish()
        await h.model.waitUntilIdle()
        #expect(h.model.state.result == "Hey.")
    }

    @Test func captureStartsWithDefaultMode() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settings.defaultModeID = ParaphraseMode.shorter.id
        await h.press()
        #expect(h.engine.streams[0].mode == .shorter)
        #expect(h.model.state.mode == .shorter)
    }

    // MARK: Replace

    @Test func replaceHidesWaitsThenReplaces() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.engine.streams[0].yield("Hi there.")
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()

        await h.model.replace()

        #expect(h.log.events == ["capture", "show", "hide", "waitForSourceFocus", "replace"])
        #expect(h.selection.replaceCalls.count == 1)
        #expect(h.selection.replaceCalls[0].text == "Hi there.")
        #expect(h.selection.replaceCalls[0].capture == makeCapture())
        #expect(!h.model.state.isVisible)
        #expect(h.model.state == PanelState())
    }

    @Test func replaceFailureReshowsPanelAndKeepsResult() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.engine.streams[0].yield("Hi there.")
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
        h.selection.replaceResult = .failure(.sourceAppGone)

        await h.model.replace()

        #expect(h.log.events.suffix(3) == ["waitForSourceFocus", "replace", "show"])
        #expect(h.presenter.shownAnchors == [makeCapture().bounds, makeCapture().bounds])
        #expect(h.model.state.isVisible)
        #expect(h.model.state.result == "Hi there.")
        #expect(
            h.model.state.replaceFailure == "Notes has quit, so the text can't be put back. "
                + "Copy it instead.")
        #expect(h.model.state.canCopy)
        #expect(!h.model.state.canReplace)
    }

    @Test func replaceCanBeRetriedWhenARetryCouldHelp() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.engine.streams[0].yield("Hi there.")
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()

        h.selection.replaceResult = .failure(.sourceAppNotFrontmost)
        await h.model.replace()
        #expect(h.model.state.replaceFailure?.contains("Notes") == true)
        #expect(h.model.state.canReplace)

        h.selection.replaceResult = .success(.pasteFallback)
        await h.model.replace()
        #expect(h.selection.replaceCalls.count == 2)
        #expect(!h.model.state.isVisible)
    }

    @Test(arguments: [
        ReplaceError.notTrusted, .sourceAppGone, .sourceAppNotFrontmost, .secureField,
        .secureInputActive, .pasteFailed,
    ])
    func everyReplaceErrorHasWords(error: ReplaceError) async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.engine.streams[0].yield("Hi there.")
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
        h.selection.replaceResult = .failure(error)
        await h.model.replace()
        let words = h.model.state.replaceFailure ?? ""
        #expect(!words.isEmpty)
        #expect(h.model.state.result == "Hi there.")
        if error == .secureInputActive { #expect(words.contains("Secure keyboard entry")) }
        if error == .notTrusted { #expect(words.contains("System Settings")) }
    }

    @Test func replaceIsRefusedWhenNotAllowed() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        await h.model.replace()
        #expect(h.selection.replaceCalls.isEmpty)
        #expect(!h.log.events.contains("hide"))
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
    }

    // MARK: Capture errors

    @Test(arguments: [CaptureError.nothingSelected, .noFocusedElement])
    func nothingToCaptureOpensCompose(error: CaptureError) async {
        let h = Harness(capture: .failure(error))
        defer { h.cleanup() }
        await h.press()
        #expect(h.model.state.content == .compose)
        #expect(h.model.state.composeText == "")
        #expect(h.model.state.phase == .idle)
        #expect(h.model.state.isVisible)
        #expect(h.presenter.shownAnchors.count == 1)
        #expect(h.presenter.shownAnchors[0] == nil)
        #expect(h.engine.streams.isEmpty)
    }

    @Test func notTrustedShowsOnboardingNotThePanel() async {
        let h = Harness(capture: .failure(.notTrusted))
        defer { h.cleanup() }
        await h.press()
        #expect(h.log.events == ["capture", "onboarding"])
        #expect(!h.model.state.isVisible)
        #expect(h.presenter.shownAnchors.isEmpty)
    }

    @Test func secureFieldShowsItsNotice() async {
        let h = Harness(capture: .failure(.secureField))
        defer { h.cleanup() }
        await h.press()
        #expect(h.model.state.content == .notice(.secureField))
        #expect(h.model.state.isVisible)
        #expect(PanelNotice.secureField.message == "Paraphrasely never reads password fields.")
        #expect(h.presenter.shownAnchors == [nil])
        #expect(h.engine.streams.isEmpty)
    }

    @Test func secureInputShowsADifferentNotice() async {
        let h = Harness(capture: .failure(.secureInputActive))
        defer { h.cleanup() }
        await h.press()
        #expect(h.model.state.content == .notice(.secureInputActive))
        let message = PanelNotice.secureInputActive.message
        #expect(message.contains("Secure Keyboard Entry"))
        #expect(!message.contains("password"))
        #expect(message != PanelNotice.secureField.message)
    }

    // MARK: Request errors

    struct ErrorCase: Sendable {
        var error: ParaphraseError
        var contains: [String]
        var actions: Set<PanelAction>
    }

    nonisolated static let url = URL(string: "http://127.0.0.1:8000")!

    nonisolated static let errorCases: [ErrorCase] = [
        ErrorCase(
            error: .serverUnreachable(baseURL: url),
            contains: ["Can't reach the model server at http://127.0.0.1:8000", "Settings"],
            actions: [.tryAgain, .openSettings]),
        ErrorCase(
            error: .modelNotOffered(requested: "big", offered: ["small", "tiny"]),
            contains: ["\"big\"", "small, tiny"], actions: [.tryAgain, .openSettings]),
        ErrorCase(
            error: .noChatModel(offered: ["embed"]),
            contains: ["no chat model", "embed"], actions: [.tryAgain, .openSettings]),
        ErrorCase(
            error: .requestFailed(status: 500, message: "boom"),
            contains: ["500", "boom"], actions: [.tryAgain]),
        ErrorCase(
            error: .requestFailed(status: nil, message: "no text"),
            contains: ["no text"], actions: [.tryAgain]),
        ErrorCase(
            error: .inputTooLong(estimatedTokens: 5000, limit: 2000),
            contains: [
                "The text is too long for the model: about 5000 tokens",
                "accepts about 2000", "Select a shorter passage.",
            ],
            actions: []),
        ErrorCase(
            error: .emptyInput, contains: ["There is no text to paraphrase."], actions: []),
    ]

    @Test(arguments: errorCases)
    func requestErrorShowsMessageAndActions(testCase: ErrorCase) async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.engine.streams[0].yield("partial")
        h.engine.streams[0].fail(testCase.error)
        await h.model.waitUntilIdle()

        guard case .failed(let issue) = h.model.state.phase else {
            Issue.record("expected a failure, got \(h.model.state.phase)")
            return
        }
        for part in testCase.contains { #expect(issue.message.contains(part)) }
        #expect(issue.actions == testCase.actions)
        #expect(h.model.state.result == "")
        #expect(h.model.state.canTryAgain == testCase.actions.contains(.tryAgain))
        #expect(h.model.state.showsOpenSettings == testCase.actions.contains(.openSettings))
        #expect(!h.model.state.canReplace)
    }

    @Test func foreignErrorBecomesARequestFailure() async {
        struct Odd: LocalizedError { var errorDescription: String? { "odd trouble" } }
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.engine.streams[0].fail(Odd())
        await h.model.waitUntilIdle()
        guard case .failed(let issue) = h.model.state.phase else {
            Issue.record("expected a failure")
            return
        }
        #expect(issue.message.contains("odd trouble"))
        #expect(issue.actions == [.tryAgain])
    }

    @Test func truncatedKeepsTheTextButOffersNoReplace() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.engine.streams[0].yield("Hi th")
        h.engine.streams[0].fail(ParaphraseError.outputTruncated)
        await h.model.waitUntilIdle()

        #expect(h.model.state.phase == .truncated)
        #expect(h.model.state.result == "Hi th")
        #expect(!h.model.state.canReplace)
        #expect(h.model.state.canCopy)
        #expect(h.model.state.canTryAgain)
        #expect(h.model.state.truncationMessage != nil)
        await h.model.replace()
        #expect(h.selection.replaceCalls.isEmpty)
    }

    @Test(arguments: [ParaphraseError.cancelled as Error, CancellationError()])
    func cancellationShowsNothing(error: Error) async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.engine.streams[0].fail(error)
        await h.model.waitUntilIdle()
        #expect(h.model.state.phase == .idle)
        #expect(h.model.state.result == "")
        #expect(h.model.state.isVisible)
    }

    // MARK: Compose

    @Test func composeSendsTheTypedText() async {
        let h = Harness(capture: .failure(.nothingSelected))
        defer { h.cleanup() }
        await h.press()
        #expect(!h.model.state.canReplace)
        #expect(!h.model.state.canCopy)

        h.model.setComposeText("Some words of mine.")
        h.model.selectMode(.formal)
        #expect(h.engine.streams.count == 1)
        #expect(h.engine.streams[0].text == "Some words of mine.")
        #expect(h.engine.streams[0].mode == .formal)
        h.engine.streams[0].yield("Certain words of mine.")
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
        #expect(h.model.state.original == "Some words of mine.")
        #expect(!h.model.state.canReplace)
        #expect(h.model.state.canCopy)

        h.model.copyResult()
        #expect(h.clipboard.copied == ["Certain words of mine."])
        #expect(h.model.state.didCopy)

        h.model.setComposeText("Other words.")
        h.model.paraphraseCompose()
        #expect(h.engine.streams.count == 2)
        #expect(h.engine.streams[1].text == "Other words.")
        #expect(h.engine.streams[1].mode == .formal)
        #expect(!h.model.state.didCopy)
        h.engine.streams[1].finish()
        await h.model.waitUntilIdle()
    }

    @Test func composeWithEmptyTextOnlySetsTheMode() async {
        let h = Harness(capture: .failure(.nothingSelected))
        defer { h.cleanup() }
        await h.press()
        h.model.selectMode(.longer)
        #expect(h.model.state.mode == .longer)
        #expect(h.engine.streams.isEmpty)
        #expect(h.model.state.phase == .idle)

        h.model.paraphraseCompose()
        #expect(h.engine.streams.isEmpty)
        guard case .failed(let issue) = h.model.state.phase else {
            Issue.record("expected the empty-input message")
            return
        }
        #expect(issue.message == "There is no text to paraphrase.")
    }

    @Test func copyPutsTheResultOnTheClipboardAndKeepsThePanelOpen() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.model.copyResult()
        #expect(h.clipboard.copied.isEmpty)
        h.engine.streams[0].yield("Hi.")
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
        h.model.copyResult()
        #expect(h.clipboard.copied == ["Hi."])
        #expect(h.model.state.didCopy)
        #expect(h.model.state.isVisible)
    }

    @Test func openSettingsAsksThePresenter() async {
        let h = Harness()
        defer { h.cleanup() }
        h.model.openSettings()
        #expect(h.log.events == ["settings"])
    }

    // MARK: Hotkey

    @Test func hotkeyWhileVisibleClosesAndCancels() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        let task = h.model.activeTask

        h.model.hotkeyPressed()
        await task?.value

        #expect(h.log.events == ["capture", "show", "hide"])
        #expect(h.selection.captureCalls == 1)
        #expect(h.model.state == PanelState())
        #expect(h.engine.streams[0].wasCancelled)
        h.engine.streams[0].yield("late")
        await h.model.waitUntilIdle()
        #expect(h.model.state.result == "")
    }

    @Test func hotkeyInOwnAppOpensComposeWithoutCapturing() async {
        let h = Harness()
        defer { h.cleanup() }
        h.presenter.isOwnAppActive = true
        h.model.hotkeyPressed()
        #expect(h.model.state.content == .compose)
        #expect(h.model.state.isVisible)
        #expect(h.selection.captureCalls == 0)
        #expect(h.presenter.shownAnchors == [nil])
    }

    @Test func hotkeyDuringCaptureIsIgnored() async {
        let h = Harness()
        defer { h.cleanup() }
        h.selection.holdCapture = true
        h.model.hotkeyPressed()
        await eventually { h.selection.isHolding }
        #expect(h.model.state.isCapturing)
        #expect(!h.model.state.isVisible)
        #expect(h.presenter.shownAnchors.isEmpty)

        h.model.hotkeyPressed()
        h.model.hotkeyPressed()
        #expect(h.selection.captureCalls == 1)

        h.selection.releaseCapture()
        await h.model.captureTask?.value
        #expect(h.model.state.isVisible)
        #expect(!h.model.state.isCapturing)
        #expect(h.engine.streams.count == 1)
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
    }

    // MARK: Show changes

    @Test func changesStartFromTheSettingAndNeedACompleteResult() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settings.showChangesByDefault = true
        await h.press()
        #expect(h.model.state.showChanges)
        #expect(h.model.state.diffSegments == nil)

        h.engine.streams[0].yield("Hello there.")
        await eventually { h.model.state.result == "Hello there." }
        #expect(h.model.state.diffSegments == nil)

        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
        let segments = h.model.state.diffSegments
        #expect(segments == WordDiff.diff(original: "Hello world.", revised: "Hello there."))
        #expect(segments?.isEmpty == false)

        h.model.toggleShowChanges()
        #expect(h.model.state.diffSegments == nil)
        h.model.setShowChanges(true)
        #expect(h.model.state.diffSegments != nil)
    }

    @Test func changesAreOffByDefault() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        #expect(!h.model.state.showChanges)
        h.engine.streams[0].yield("Hi.")
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
        #expect(h.model.state.diffSegments == nil)
    }

    @Test func fixtureShowsAnyStateWithoutDrivingWork() {
        let h = Harness()
        defer { h.cleanup() }
        var state = PanelState()
        state.isVisible = true
        state.result = "x"
        state.phase = .done
        let model = PanelModel.fixture(state: state, settings: h.settings)
        #expect(model.state == state)
        #expect(model.activeTask == nil)
    }

    // MARK: Translate

    @Test func translateRequestCarriesTheSettingsLanguage() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settings.defaultModeID = ParaphraseMode.translate.id
        await h.press()
        #expect(h.engine.streams[0].mode == .translate)
        #expect(h.engine.streams[0].translationLanguage == .traditionalChinese)
    }

    @Test func aLanguageChangeAppliesToTheNextRequestOfTheSameModel() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settings.defaultModeID = ParaphraseMode.translate.id
        await h.press()
        h.engine.streams[0].yield("x")
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()

        h.settingsModel.setTranslationLanguage(.japanese)
        h.model.tryAgain()
        #expect(h.engine.streams[1].translationLanguage == .japanese)

        h.settings.translationLanguage = .french
        h.model.selectMode(.formal)
        #expect(h.engine.streams[2].mode == .formal)
        #expect(h.engine.streams[2].translationLanguage == .french)
        h.engine.streams[2].finish()
        await h.model.waitUntilIdle()
    }

    @Test func pickedLanguageOverridesPreferredLanguageInTheRequest() async {
        let h = Harness(preferredLanguages: ["ja-JP"])
        defer { h.cleanup() }
        h.settingsModel.setTranslationLanguage(.german)
        h.settings.defaultModeID = ParaphraseMode.translate.id
        await h.press()
        #expect(h.engine.streams[0].translationLanguage == .german)
    }

    @Test func emptyComposeInTranslateSaysThereIsNothingToTranslate() async {
        let h = Harness(capture: .failure(.nothingSelected))
        defer { h.cleanup() }
        h.settings.defaultModeID = ParaphraseMode.translate.id
        await h.press()
        h.model.paraphraseCompose()
        guard case .failed(let issue) = h.model.state.phase else {
            Issue.record("expected the empty-input message")
            return
        }
        #expect(issue.message == "There is no text to translate.")
    }

    @Test func translateShowsNoDiffAndKeepsTheChoice() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settings.showChangesByDefault = true
        h.settings.defaultModeID = ParaphraseMode.translate.id
        await h.press()
        h.engine.streams[0].yield("Hallo Welt.")
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
        #expect(h.model.state.showChanges)
        #expect(!h.model.state.canShowChanges)
        #expect(h.model.state.diffSegments == nil)

        h.model.toggleShowChanges()
        #expect(h.model.state.showChanges)
        h.model.setShowChanges(false)
        #expect(h.model.state.showChanges)

        h.model.selectMode(.rephrase)
        #expect(h.model.state.showChanges)
        h.engine.streams[1].yield("Hello there.")
        h.engine.streams[1].finish()
        await h.model.waitUntilIdle()
        #expect(h.model.state.canShowChanges)
        #expect(h.model.state.diffSegments != nil)
    }
}
