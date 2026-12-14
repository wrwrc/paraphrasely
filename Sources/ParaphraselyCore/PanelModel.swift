import Foundation
import Observation
import ParaphraseKit
import SelectionKit

/// The panel's state machine: captures, streams, replaces and copies. No UI.
@MainActor @Observable
public final class PanelModel {
    /// What the views draw.
    public internal(set) var state: PanelState

    @ObservationIgnored private let engine: any ParaphraseService
    @ObservationIgnored private let onDevice: any OnDeviceService
    @ObservationIgnored private let selection: any SelectionProviding
    @ObservationIgnored private let presenter: any PanelPresenting
    @ObservationIgnored private let clipboard: any ClipboardWriting
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var requestID = 0
    @ObservationIgnored private var isReplacing = false
    /// The running request, kept so callers and tests can await it.
    @ObservationIgnored public private(set) var activeTask: Task<Void, Never>?
    /// The running capture, kept so callers and tests can await it.
    @ObservationIgnored public private(set) var captureTask: Task<Void, Never>?

    public init(
        engine: any ParaphraseService,
        onDevice: any OnDeviceService,
        selection: any SelectionProviding,
        presenter: any PanelPresenting,
        clipboard: any ClipboardWriting,
        settings: AppSettings
    ) {
        self.engine = engine
        self.onDevice = onDevice
        self.selection = selection
        self.presenter = presenter
        self.clipboard = clipboard
        self.settings = settings
        self.state = PanelState()
    }

    /// The modes the chips offer: the settings' list as it is now.
    public var modes: [ParaphraseMode] { settings.modes }

    /// A model showing `state` with inert dependencies, for previews of every state.
    public static func fixture(state: PanelState, settings: AppSettings) -> PanelModel {
        let model = PanelModel(
            engine: InertEngine(), onDevice: InertOnDevice(), selection: InertSelection(),
            presenter: InertPresenter(),
            clipboard: InertClipboard(), settings: settings)
        model.state = state
        return model
    }

    /// Resolves once the running capture and the request it started have finished.
    public func waitUntilIdle() async {
        await captureTask?.value
        await activeTask?.value
    }

    // MARK: Opening

    /// The global hotkey was pressed: close the panel if shown, else capture the selection.
    public func hotkeyPressed() {
        if state.isVisible {
            close()
            return
        }
        if state.isCapturing || isReplacing { return }
        if presenter.isOwnAppActive {
            openCompose()
            return
        }
        state.isCapturing = true
        captureTask = Task { [weak self] in await self?.runCapture() }
    }

    private func runCapture() async {
        let result: Result<Capture, CaptureError>
        do throws(CaptureError) {
            result = .success(try await selection.capture())
        } catch {
            result = .failure(error)
        }
        state.isCapturing = false
        switch result {
        case .success(let capture): present(capture)
        case .failure(let error): handle(error)
        }
    }

    private func present(_ capture: Capture) {
        var next = freshState(content: .capture(capture))
        next.original = capture.text
        state = next
        presenter.showPanel(near: capture.bounds)
        startRequest(capture.text, mode: next.mode)
    }

    private func handle(_ error: CaptureError) {
        switch error {
        case .nothingSelected, .noFocusedElement:
            openCompose()
        case .notTrusted:
            presenter.showOnboarding()
        case .secureField:
            showNotice(.secureField)
        case .secureInputActive:
            showNotice(.secureInputActive)
        }
    }

    private func openCompose() {
        state = freshState(content: .compose)
        presenter.showPanel(near: nil)
    }

    private func showNotice(_ notice: PanelNotice) {
        state = freshState(content: .notice(notice))
        presenter.showPanel(near: nil)
    }

    private func freshState(content: PanelContent) -> PanelState {
        var next = PanelState()
        next.isVisible = true
        next.content = content
        next.mode = settings.defaultMode
        next.showChanges = settings.showChangesByDefault
        return next
    }

    // MARK: Intents

    /// Switches the mode and sends the same text again; in an empty compose only sets the mode.
    public func selectMode(_ mode: ParaphraseMode) {
        let mode = current(mode)
        state.mode = mode
        guard let text = sourceText, !isBlank(text) else {
            cancelRequest()
            if state.phase == .streaming { state.phase = .idle }
            return
        }
        startRequest(text, mode: mode)
    }

    /// Sends the same request again, with the same text and mode.
    public func tryAgain() {
        guard state.canTryAgain else { return }
        startRequest(state.original, mode: state.mode)
    }

    /// In the compose state, sends the typed text with the current mode.
    public func paraphraseCompose() {
        guard state.isCompose else { return }
        guard !isBlank(state.composeText) else {
            cancelRequest()
            state.original = ""
            state.result = ""
            state.didCopy = false
            state.replaceFailure = nil
            state.phase = .failed(Messages.issue(for: ParaphraseError.emptyInput, mode: state.mode))
            return
        }
        startRequest(state.composeText, mode: state.mode)
    }

    /// Edits the text in the compose state.
    public func setComposeText(_ text: String) {
        guard state.isCompose else { return }
        state.composeText = text
    }

    /// Sets whether the changes are marked.
    public func setShowChanges(_ value: Bool) {
        guard state.canShowChanges else { return }
        state.showChanges = value
    }

    /// Flips whether the changes are marked.
    public func toggleShowChanges() {
        guard state.canShowChanges else { return }
        state.showChanges.toggle()
    }

    /// Puts the result in place of the selection. The panel goes first and key status must be
    /// back with the source app before the text is written. On failure the panel returns with the
    /// result kept and `replaceFailure` set; Replace is offered again only when a retry could
    /// help (the source app did not come to the front, or the paste failed).
    public func replace() async {
        guard state.canReplace, let capture = state.capture, !isReplacing else { return }
        isReplacing = true
        defer { isReplacing = false }
        let text = state.result
        state.isVisible = false
        presenter.hidePanel()
        await presenter.waitForSourceFocus()
        do throws(ReplaceError) {
            _ = try await selection.replace(capture, with: text)
            state = PanelState()
        } catch {
            let failure = Messages.replaceFailure(error, appName: capture.source.name)
            state.replaceFailure = failure.message
            state.replaceRetryable = failure.retryable
            state.isVisible = true
            presenter.showPanel(near: capture.bounds)
        }
    }

    /// Copies the result and shows "Copied"; the panel stays open.
    public func copyResult() {
        guard state.canCopy else { return }
        clipboard.copy(state.result)
        state.didCopy = true
    }

    /// Opens the settings window; the panel may stay.
    public func openSettings() {
        presenter.openSettings()
    }

    /// Cancels any request, hides the panel and resets the state.
    public func close() {
        cancelRequest()
        presenter.hidePanel()
        state = PanelState()
    }

    // MARK: Requests

    private var sourceText: String? {
        switch state.content {
        case .capture(let capture): capture.text
        case .compose: state.composeText
        case .none, .notice: nil
        }
    }

    private func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func cancelRequest() {
        requestID += 1
        activeTask?.cancel()
        activeTask = nil
    }

    /// The definition of `mode` in the settings now, so an edit made while the panel is open
    /// applies to the next request; the mode itself when it was deleted meanwhile.
    private func current(_ mode: ParaphraseMode) -> ParaphraseMode {
        settings.modes.first { $0.id == mode.id } ?? mode
    }

    private func startRequest(_ text: String, mode: ParaphraseMode) {
        let mode = current(mode)
        cancelRequest()
        let id = requestID
        state.original = text
        state.mode = mode
        state.result = ""
        state.phase = .streaming
        state.replaceFailure = nil
        state.replaceRetryable = false
        state.didCopy = false
        let language = settings.translationLanguage
        let stream =
            switch settings.modelSource {
            case .server: engine.paraphrase(text, mode: mode, translationLanguage: language)
            case .apple: onDevice.paraphrase(text, mode: mode, translationLanguage: language)
            }
        activeTask = Task { [weak self] in await self?.consume(stream, id: id) }
    }

    private func consume(_ stream: AsyncThrowingStream<String, Error>, id: Int) async {
        do {
            for try await delta in stream {
                guard id == requestID else { return }
                state.result += delta
                state.didCopy = false
            }
            guard id == requestID, !Task.isCancelled else { return }
            state.phase = .done
        } catch {
            guard id == requestID, !Task.isCancelled else { return }
            fail(with: error)
        }
    }

    private func fail(with error: Error) {
        if error is CancellationError {
            state.phase = .idle
            return
        }
        if let error = error as? ParaphraseError {
            switch error {
            case .cancelled:
                state.phase = .idle
                return
            case .outputTruncated:
                state.phase = .truncated
                return
            default:
                break
            }
        }
        state.result = ""
        state.phase = .failed(Messages.issue(for: error, mode: state.mode))
    }
}

// MARK: Inert dependencies for `fixture`

private struct InertEngine: ParaphraseService {
    func paraphrase(
        _ text: String, mode: ParaphraseMode, translationLanguage: TranslationLanguage
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish() }
    }
    func setConfiguration(_ configuration: ServerConfiguration) async {}
    func checkConnection() async -> ConnectionStatus { .noChatModel(offered: []) }
    func chatModels() async throws(ParaphraseError) -> [ServerModel] { [] }
}

private struct InertOnDevice: OnDeviceService {
    var isSystemSupported: Bool { true }
    func availability() async -> OnDeviceAvailability { .available }
    func supports(_ language: TranslationLanguage) async -> Bool { true }
    func paraphrase(
        _ text: String, mode: ParaphraseMode, translationLanguage: TranslationLanguage
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

@MainActor private final class InertSelection: SelectionProviding {
    func capture() async throws(CaptureError) -> Capture { throw .nothingSelected }
    func replace(
        _ capture: Capture, with text: String
    ) async throws(ReplaceError) -> ReplaceMethod { .accessibility }
}

@MainActor private final class InertPresenter: PanelPresenting {
    var isOwnAppActive: Bool { false }
    func showPanel(near anchor: CGRect?) {}
    func hidePanel() {}
    func waitForSourceFocus() async {}
    func showOnboarding() {}
    func openSettings() {}
}

@MainActor private final class InertClipboard: ClipboardWriting {
    func copy(_ text: String) {}
}
