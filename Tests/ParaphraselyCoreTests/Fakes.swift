import CoreGraphics
import Foundation
import ParaphraseKit
import SelectionKit
import Testing

@testable import ParaphraselyCore

/// An ordered log shared by the fakes, so a test can assert what happened before what.
@MainActor final class EventLog {
    private(set) var events: [String] = []
    func add(_ event: String) { events.append(event) }
}

/// One stream the fake engine handed out, which the test drives by hand.
final class StreamHandle: @unchecked Sendable {
    let text: String
    let mode: ParaphraseMode
    let translationLanguage: TranslationLanguage
    private let lock = NSLock()
    private var continuation: AsyncThrowingStream<String, Error>.Continuation?
    private var wasCancelledFlag = false

    init(text: String, mode: ParaphraseMode, translationLanguage: TranslationLanguage) {
        self.text = text
        self.mode = mode
        self.translationLanguage = translationLanguage
    }

    func attach(_ continuation: AsyncThrowingStream<String, Error>.Continuation) {
        lock.withLock { self.continuation = continuation }
        continuation.onTermination = { [weak self] reason in
            guard let self else { return }
            if case .cancelled = reason { self.lock.withLock { self.wasCancelledFlag = true } }
        }
    }

    var wasCancelled: Bool { lock.withLock { wasCancelledFlag } }

    func yield(_ text: String) { lock.withLock { continuation }?.yield(text) }
    func finish() { lock.withLock { continuation }?.finish() }
    func fail(_ error: Error) { lock.withLock { continuation }?.finish(throwing: error) }
}

final class FakeEngine: ParaphraseService, @unchecked Sendable {
    private let lock = NSLock()
    private var handles: [StreamHandle] = []
    private var configs: [ServerConfiguration] = []
    private var gated: [CheckedContinuation<ConnectionStatus, Never>] = []
    private var gateChecksFlag = false
    private var checkCountValue = 0
    private var chatModelsCountValue = 0
    private var setConfigurationCountValue = 0
    private var modelsResult: [ServerModel] = []
    private var checkResultValue: ConnectionStatus = .noChatModel(offered: [])

    /// The streams handed out so far, in order.
    var streams: [StreamHandle] { lock.withLock { handles } }
    var configurations: [ServerConfiguration] { lock.withLock { configs } }
    var checkCount: Int { lock.withLock { checkCountValue } }
    var chatModelsCount: Int { lock.withLock { chatModelsCountValue } }
    var setConfigurationCount: Int { lock.withLock { setConfigurationCountValue } }
    var pendingChecks: Int { lock.withLock { gated.count } }
    var gateChecks: Bool {
        get { lock.withLock { gateChecksFlag } }
        set { lock.withLock { gateChecksFlag = newValue } }
    }
    var checkResult: ConnectionStatus {
        get { lock.withLock { checkResultValue } }
        set { lock.withLock { checkResultValue = newValue } }
    }
    var models: [ServerModel] {
        get { lock.withLock { modelsResult } }
        set { lock.withLock { modelsResult = newValue } }
    }

    func paraphrase(
        _ text: String, mode: ParaphraseMode, translationLanguage: TranslationLanguage
    ) -> AsyncThrowingStream<String, Error> {
        let handle = StreamHandle(
            text: text, mode: mode, translationLanguage: translationLanguage)
        lock.withLock { handles.append(handle) }
        return AsyncThrowingStream { handle.attach($0) }
    }

    func setConfiguration(_ configuration: ServerConfiguration) async {
        lock.withLock {
            configs.append(configuration)
            setConfigurationCountValue += 1
        }
    }

    func checkConnection() async -> ConnectionStatus {
        let hold = lock.withLock {
            checkCountValue += 1
            return gateChecksFlag
        }
        guard hold else { return checkResult }
        return await withCheckedContinuation { continuation in
            lock.withLock { gated.append(continuation) }
        }
    }

    /// Answers the `index`th gated check (in the order they began).
    func resolveCheck(_ index: Int, with status: ConnectionStatus) {
        let continuation = lock.withLock { gated[index] }
        continuation.resume(returning: status)
    }

    func chatModels() async throws(ParaphraseError) -> [ServerModel] {
        lock.withLock { chatModelsCountValue += 1 }
        return models
    }
}

/// A fake of Apple's on-device model that records every call and hands out streams the test
/// drives by hand.
final class FakeOnDevice: OnDeviceService, @unchecked Sendable {
    private let lock = NSLock()
    private var handles: [StreamHandle] = []
    private var availabilityCallCount = 0
    private var supportsCalls: [TranslationLanguage] = []
    private var supportedValue = Set(TranslationLanguage.allCases)
    private var availabilityValue: OnDeviceAvailability = .available
    private var systemSupportedValue = true

    init(isSystemSupported: Bool = true) { systemSupportedValue = isSystemSupported }

    var streams: [StreamHandle] { lock.withLock { handles } }
    var availabilityCalls: Int { lock.withLock { availabilityCallCount } }
    var supportsLanguages: [TranslationLanguage] { lock.withLock { supportsCalls } }
    /// Every call of any kind, so "never called" is one check.
    var totalCalls: Int {
        lock.withLock { handles.count + availabilityCallCount + supportsCalls.count }
    }
    var availabilityResult: OnDeviceAvailability {
        get { lock.withLock { availabilityValue } }
        set { lock.withLock { availabilityValue = newValue } }
    }
    /// The languages the fake lists as supported.
    var supportedLanguages: Set<TranslationLanguage> {
        get { lock.withLock { supportedValue } }
        set { lock.withLock { supportedValue = newValue } }
    }
    var isSystemSupported: Bool {
        get { lock.withLock { systemSupportedValue } }
        set { lock.withLock { systemSupportedValue = newValue } }
    }

    func availability() async -> OnDeviceAvailability {
        lock.withLock {
            availabilityCallCount += 1
            return availabilityValue
        }
    }

    func supports(_ language: TranslationLanguage) async -> Bool {
        lock.withLock {
            supportsCalls.append(language)
            return supportedValue.contains(language)
        }
    }

    func paraphrase(
        _ text: String, mode: ParaphraseMode, translationLanguage: TranslationLanguage
    ) -> AsyncThrowingStream<String, Error> {
        let handle = StreamHandle(
            text: text, mode: mode, translationLanguage: translationLanguage)
        lock.withLock { handles.append(handle) }
        return AsyncThrowingStream { handle.attach($0) }
    }
}

@MainActor final class FakeSelection: SelectionProviding {
    var captureResult: Result<Capture, CaptureError>
    var replaceResult: Result<ReplaceMethod, ReplaceError> = .success(.accessibility)
    /// When true, `capture()` waits for `releaseCapture()`.
    var holdCapture = false
    private(set) var captureCalls = 0
    private(set) var replaceCalls: [(capture: Capture, text: String)] = []
    private var gate: CheckedContinuation<Void, Never>?
    private let log: EventLog

    init(log: EventLog, capture: Result<Capture, CaptureError>) {
        self.log = log
        self.captureResult = capture
    }

    var isHolding: Bool { gate != nil }

    func releaseCapture() {
        gate?.resume()
        gate = nil
    }

    func capture() async throws(CaptureError) -> Capture {
        captureCalls += 1
        log.add("capture")
        if holdCapture {
            await withCheckedContinuation { gate = $0 }
        }
        return try captureResult.get()
    }

    func replace(
        _ capture: Capture, with text: String
    ) async throws(ReplaceError) -> ReplaceMethod {
        log.add("replace")
        replaceCalls.append((capture, text))
        return try replaceResult.get()
    }
}

@MainActor final class FakePresenter: PanelPresenting {
    var isOwnAppActive = false
    private(set) var shownAnchors: [CGRect?] = []
    private let log: EventLog

    init(log: EventLog) { self.log = log }

    func showPanel(near anchor: CGRect?) {
        shownAnchors.append(anchor)
        log.add("show")
    }
    func hidePanel() { log.add("hide") }
    func waitForSourceFocus() async { log.add("waitForSourceFocus") }
    func showOnboarding() { log.add("onboarding") }
    func openSettings() { log.add("settings") }
}

@MainActor final class FakeClipboard: ClipboardWriting {
    private(set) var copied: [String] = []
    func copy(_ text: String) { copied.append(text) }
}

@MainActor final class FakeRegistrar: HotkeyRegistering {
    private(set) var hotkey: Hotkey?
    private(set) var attempts: [Hotkey] = []
    var error: HotkeyError?
    private var handler: (@MainActor () -> Void)?

    func register(_ hotkey: Hotkey, handler: @escaping @MainActor () -> Void) throws(HotkeyError) {
        attempts.append(hotkey)
        if let error { throw error }
        self.hotkey = hotkey
        self.handler = handler
    }

    func press() { handler?() }
}

func makeCapture(
    text: String = "Hello world.", bounds: CGRect? = CGRect(x: 100, y: 500, width: 80, height: 16)
) -> Capture {
    Capture(
        text: text,
        source: SourceApp(pid: 42, bundleIdentifier: "com.example.notes", name: "Notes"),
        element: nil, selectedRange: nil, bounds: bounds, method: .accessibility)
}

/// Waits, by yielding to other tasks (never sleeping), until `condition` holds.
@MainActor func eventually(
    _ condition: @MainActor () -> Bool, sourceLocation: SourceLocation = #_sourceLocation
) async {
    for _ in 0..<100_000 {
        if condition() { return }
        await Task.yield()
    }
}

/// Everything a test needs, wired together on a throwaway `UserDefaults` suite.
@MainActor final class Harness {
    let log = EventLog()
    let engine = FakeEngine()
    let onDevice = FakeOnDevice()
    let selection: FakeSelection
    let presenter: FakePresenter
    let clipboard = FakeClipboard()
    let registrar = FakeRegistrar()
    let suiteName = "ParaphraselyCoreTests-\(UUID())"
    let defaults: UserDefaults
    let settings: AppSettings
    let model: PanelModel
    let settingsModel: SettingsModel

    init(
        capture: Result<Capture, CaptureError> = .success(makeCapture()),
        preferredLanguages: [String] = ["en-US"]
    ) {
        defaults = UserDefaults(suiteName: suiteName)!
        settings = AppSettings(defaults: defaults, preferredLanguages: preferredLanguages)
        selection = FakeSelection(log: log, capture: capture)
        presenter = FakePresenter(log: log)
        model = PanelModel(
            engine: engine, onDevice: onDevice, selection: selection, presenter: presenter,
            clipboard: clipboard, settings: settings)
        settingsModel = SettingsModel(
            settings: settings, engine: engine, onDevice: onDevice, registrar: registrar)
    }

    func cleanup() { defaults.removePersistentDomain(forName: suiteName) }

    /// Presses the hotkey and waits for the capture to finish (the stream is then open).
    func press() async {
        model.hotkeyPressed()
        await model.captureTask?.value
    }
}
