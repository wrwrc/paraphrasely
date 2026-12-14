import Foundation
import ParaphraseKit
import SelectionKit
import Testing

@testable import ParaphraselyCore

private func unavailableWording(_ reason: OnDeviceUnavailableReason) -> String {
    switch reason {
    case .systemTooOld:
        "Apple Intelligence needs macOS 27 or later."
    case .deviceNotEligible:
        "This Mac can't run Apple Intelligence."
    case .appleIntelligenceNotEnabled:
        "Apple Intelligence is turned off. "
            + "Turn it on in System Settings > Apple Intelligence & Siri."
    case .modelNotReady:
        "Apple Intelligence is still getting its model ready (it may be downloading). "
            + "Try again later."
    }
}

/// Runs the same steps a session goes through: start, a check, a language change.
@MainActor private func runSession(_ h: Harness) async {
    h.settingsModel.start()
    await h.settingsModel.waitUntilSettled()
    await h.settingsModel.checkConnection()
    h.settingsModel.setTranslationLanguage(.french)
    await h.settingsModel.waitUntilSettled()
    await h.press()
}

// MARK: The stored setting

struct ModelSourceStorageTests {
    private func suite() -> (UserDefaults, String) {
        let name = "ModelSourceStorageTests-\(UUID())"
        return (UserDefaults(suiteName: name)!, name)
    }

    @MainActor @Test func aMissingStoredValueMeansTheServer() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(
            AppSettings(defaults: defaults, preferredLanguages: ["en-US"]).modelSource == .server)
    }

    @MainActor @Test func anUnknownStoredValueMeansTheServer() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("cloud", forKey: "modelSource")
        #expect(
            AppSettings(defaults: defaults, preferredLanguages: ["en-US"]).modelSource == .server)
    }

    @MainActor @Test func creatingTheSettingsStoresNothingForTheSource() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        _ = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        #expect(defaults.object(forKey: "modelSource") == nil)
    }

    @MainActor @Test func pickingAppleStoresItsRawValue() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        settings.modelSource = .apple
        #expect(defaults.string(forKey: "modelSource") == "apple")
    }

    @MainActor @Test func aPickSurvivesARelaunch() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let first = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        first.modelSource = .apple
        let second = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        #expect(second.modelSource == .apple)
    }
}

// MARK: Routing and isolation

@MainActor
struct ModelSourceRoutingTests {
    @Test func withAppleChosenAHotkeyPressGoesToTheOnDeviceModelOnly() async {
        let h = Harness(capture: .success(makeCapture(text: "Some words.")))
        defer { h.cleanup() }
        h.settings.modelSource = .apple
        h.settings.translationLanguage = .german
        h.settings.defaultModeID = ParaphraseMode.formal.id
        await h.press()

        #expect(h.engine.streams.isEmpty)
        #expect(h.onDevice.streams.count == 1)
        #expect(h.onDevice.streams[0].text == "Some words.")
        #expect(h.onDevice.streams[0].mode == .formal)
        #expect(h.onDevice.streams[0].translationLanguage == .german)
    }

    @Test func withTheServerChosenAHotkeyPressGoesToTheServerOnly() async {
        let h = Harness(capture: .success(makeCapture(text: "Some words.")))
        defer { h.cleanup() }
        h.settings.translationLanguage = .german
        h.settings.defaultModeID = ParaphraseMode.formal.id
        await h.press()

        #expect(h.onDevice.streams.isEmpty)
        #expect(h.engine.streams.count == 1)
        #expect(h.engine.streams[0].text == "Some words.")
        #expect(h.engine.streams[0].mode == .formal)
        #expect(h.engine.streams[0].translationLanguage == .german)
    }

    @Test func theSourceIsReadWhenEachRequestStarts() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        #expect(h.engine.streams.count == 1)
        h.engine.streams[0].yield("Hi.")
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
        h.settings.modelSource = .apple
        h.model.tryAgain()
        #expect(h.engine.streams.count == 1)
        #expect(h.onDevice.streams.count == 1)
    }

    @Test func withTheServerChosenTheOnDeviceServiceIsNeverCalled() async {
        let h = Harness()
        defer { h.cleanup() }
        await runSession(h)
        #expect(h.engine.checkCount > 0)
        #expect(h.engine.streams.count == 1)
        #expect(h.onDevice.totalCalls == 0)
    }

    @Test func withAppleChosenTheServerIsNeitherCheckedNorListedNorAsked() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settings.modelSource = .apple
        await runSession(h)
        #expect(h.engine.checkCount == 0)
        #expect(h.engine.chatModelsCount == 0)
        #expect(h.engine.streams.isEmpty)
        #expect(h.onDevice.availabilityCalls > 0)
        #expect(h.onDevice.streams.count == 1)
    }

    @Test func switchingToAppleStopsEveryServerCheck() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settingsModel.start()
        await h.settingsModel.waitUntilSettled()
        let checks = h.engine.checkCount
        let lists = h.engine.chatModelsCount
        #expect(checks > 0)
        #expect(h.settingsModel.setModelSource(.apple))
        await h.settingsModel.waitUntilSettled()
        await h.settingsModel.checkConnection()
        h.settingsModel.applyServerAddress("http://10.0.0.5:8000")
        h.settingsModel.setModelName("some-model")
        await h.settingsModel.waitUntilSettled()
        #expect(h.engine.checkCount == checks)
        #expect(h.engine.chatModelsCount == lists)
    }

    @Test func switchingBackToTheServerChecksTheServerAgain() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settings.modelSource = .apple
        h.settingsModel.start()
        await h.settingsModel.waitUntilSettled()
        #expect(h.engine.checkCount == 0)
        #expect(h.settingsModel.setModelSource(.server))
        await h.settingsModel.waitUntilSettled()
        #expect(h.engine.checkCount == 1)
        #expect(h.engine.chatModelsCount == 1)
    }
}

// MARK: Choosing Apple

@MainActor
struct ModelSourceChoiceTests {
    @Test func appleIsRefusedWhenTheSystemIsTooOldAndNothingIsStored() async {
        let h = Harness()
        defer { h.cleanup() }
        h.onDevice.isSystemSupported = false
        #expect(!h.settingsModel.canChooseOnDevice)
        #expect(h.settingsModel.setModelSource(.apple) == false)
        #expect(h.settings.modelSource == .server)
        #expect(h.defaults.object(forKey: "modelSource") == nil)
        #expect(h.settingsModel.onDeviceChoiceNote == "Apple Intelligence needs macOS 27 or later.")
        await h.settingsModel.waitUntilSettled()
        #expect(h.onDevice.totalCalls == 0)
    }

    @Test func appleIsAllowedAndStoredWhenTheSystemSupportsIt() async {
        let h = Harness()
        defer { h.cleanup() }
        #expect(h.settingsModel.canChooseOnDevice)
        #expect(h.settingsModel.onDeviceChoiceNote == nil)
        #expect(h.settingsModel.setModelSource(.apple))
        #expect(h.settings.modelSource == .apple)
        #expect(h.defaults.string(forKey: "modelSource") == "apple")
        await h.settingsModel.waitUntilSettled()
        #expect(h.onDevice.availabilityCalls == 1)
    }

    @Test func theServerIsAlwaysChoosable() {
        let h = Harness()
        defer { h.cleanup() }
        h.onDevice.isSystemSupported = false
        #expect(h.settingsModel.setModelSource(.server))
        #expect(h.defaults.string(forKey: "modelSource") == "server")
    }
}

// MARK: Wording

@MainActor
struct ModelSourceWordingTests {
    @Test(arguments: OnDeviceUnavailableReason.allCases)
    func settingsSummaryNamesEachUnavailableReason(reason: OnDeviceUnavailableReason) async {
        let h = Harness()
        defer { h.cleanup() }
        h.onDevice.availabilityResult = .unavailable(reason)
        h.settingsModel.setModelSource(.apple)
        await h.settingsModel.waitUntilSettled()
        #expect(h.settingsModel.connectionSummary == unavailableWording(reason))
        #expect(h.settingsModel.connectionDetail == nil)
    }

    @Test(arguments: OnDeviceUnavailableReason.allCases)
    func panelFailureNamesEachUnavailableReason(reason: OnDeviceUnavailableReason) async {
        let h = Harness()
        defer { h.cleanup() }
        h.settings.modelSource = .apple
        await h.press()
        h.onDevice.streams[0].fail(ParaphraseError.onDeviceUnavailable(reason))
        await h.model.waitUntilIdle()

        guard case .failed(let issue) = h.model.state.phase else {
            Issue.record("expected a failure")
            return
        }
        #expect(issue.message == unavailableWording(reason))
        #expect(
            issue.actions
                == (reason == .modelNotReady ? [.tryAgain, .openSettings] : [.openSettings]))
    }

    @Test func availableReadsAsUsingAppleIntelligence() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settingsModel.setModelSource(.apple)
        #expect(h.settingsModel.connectionSummary == "Not checked yet")
        await h.settingsModel.waitUntilSettled()
        #expect(h.settingsModel.connectionSummary == "Using Apple Intelligence (on this Mac)")
        #expect(h.settingsModel.onDeviceAvailability == .available)
        #expect(!h.settingsModel.isChecking)
    }

    @Test func theServerSummaryIsUnchangedByTheOnDeviceState() async {
        let h = Harness()
        defer { h.cleanup() }
        h.onDevice.availabilityResult = .unavailable(.deviceNotEligible)
        h.settingsModel.showFixture(
            connection: .ready(model: ServerModel(id: "m1")), models: [],
            onDeviceAvailability: .unavailable(.deviceNotEligible))
        #expect(h.settingsModel.connectionSummary == "Connected: m1")
    }

    @Test func guardrailViolationBecomesItsPanelFailure() async {
        let issue = await failure(of: ParaphraseError.guardrailViolation)
        #expect(
            issue?.message
                == "Apple's safety guardrails stopped this request, so there is no rewrite.")
        #expect(issue?.actions == [.tryAgain])
    }

    @Test func refusalBecomesItsPanelFailure() async {
        let issue = await failure(of: ParaphraseError.refusal)
        #expect(issue?.message == "Apple's model refused to rewrite this text.")
        #expect(issue?.actions == [.tryAgain])
    }

    @Test func unsupportedLanguageNamesTheLanguage() async {
        let issue = await failure(of: ParaphraseError.unsupportedLanguage(languageCode: "th"))
        #expect(
            issue?.message
                == "Apple's model doesn't support Thai, so it can't do this request.")
        #expect(issue?.actions == [.openSettings])
    }

    @Test func unsupportedLanguageFallsBackToTheCodeWhenItHasNoName() async {
        let issue = await failure(of: ParaphraseError.unsupportedLanguage(languageCode: "zzzz"))
        #expect(issue?.message.contains("zzzz") == true)
    }

    @Test func aTruncatedOnDeviceResultKeepsTheTextAndOffersNoReplace() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settings.modelSource = .apple
        await h.press()
        h.onDevice.streams[0].yield("Hi th")
        h.onDevice.streams[0].fail(ParaphraseError.outputTruncated)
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

    private func failure(of error: ParaphraseError) async -> PanelIssue? {
        let h = Harness()
        defer { h.cleanup() }
        h.settings.modelSource = .apple
        await h.press()
        h.onDevice.streams[0].fail(error)
        await h.model.waitUntilIdle()
        guard case .failed(let issue) = h.model.state.phase else {
            Issue.record("expected a failure")
            return nil
        }
        return issue
    }
}

// MARK: The translation caption

@MainActor
struct ModelSourceTranslationTests {
    @Test func aLanguageTheModelDoesNotListIsFlaggedAndFlipsBackWhenChanged() async {
        let h = Harness()
        defer { h.cleanup() }
        h.onDevice.supportedLanguages = [.french]
        h.settings.translationLanguage = .thai
        h.settingsModel.setModelSource(.apple)
        await h.settingsModel.waitUntilSettled()
        #expect(!h.settingsModel.isTranslationLanguageListedOnDevice)
        #expect(
            h.settingsModel.translationNote
                == "Apple's model doesn't list Thai. "
                + "Translation may still work; check the result.")

        h.settingsModel.setTranslationLanguage(.french)
        await h.settingsModel.waitUntilSettled()
        #expect(h.settingsModel.isTranslationLanguageListedOnDevice)
        #expect(h.settingsModel.translationNote == nil)

        h.settingsModel.setTranslationLanguage(.thai)
        await h.settingsModel.waitUntilSettled()
        #expect(!h.settingsModel.isTranslationLanguageListedOnDevice)
    }

    @Test func withTheServerChosenThereIsNoCaptionAndNoQuestionToTheModel() async {
        let h = Harness()
        defer { h.cleanup() }
        h.onDevice.supportedLanguages = []
        h.settingsModel.setTranslationLanguage(.thai)
        await h.settingsModel.waitUntilSettled()
        #expect(h.settingsModel.translationNote == nil)
        #expect(h.onDevice.totalCalls == 0)
    }
}

// MARK: No network with Apple chosen

/// Records, and fails, every request to the hosts it was told to watch; any other host is left
/// alone. Registered globally, so it also sees requests made through `URLSession.shared`.
private final class HostRecorder: URLProtocol, @unchecked Sendable {
    // @unchecked: URLProtocol is not Sendable; the registry is guarded by `lock`.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var recorded: [String: [URL]] = [:]

    static func watch(_ host: String) {
        lock.withLock { recorded[host] = [] }
    }

    static func requests(to host: String) -> [URL] {
        lock.withLock { recorded[host] ?? [] }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host else { return false }
        return lock.withLock { recorded[host] != nil }
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        if let url = request.url, let host = url.host {
            Self.lock.withLock { Self.recorded[host, default: []].append(url) }
        }
        client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
    }

    override func stopLoading() {}
}

@MainActor
@Suite(.serialized)
struct ModelSourceNetworkTests {
    private struct Wiring {
        let host: String
        let defaults: UserDefaults
        let suiteName: String
        let settings: AppSettings
        let onDevice: FakeOnDevice
        let panel: PanelModel
        let settingsModel: SettingsModel
        let selection: FakeSelection

        func cleanup() { defaults.removePersistentDomain(forName: suiteName) }
    }

    private func wire(source: ModelSource) -> Wiring {
        let host = "source-\(UUID().uuidString.lowercased()).test"
        HostRecorder.watch(host)
        let suiteName = "ModelSourceNetworkTests-\(UUID())"
        let defaults = UserDefaults(suiteName: suiteName)!
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        settings.serverAddress = "http://\(host)"
        settings.modelSource = source
        let engine = ParaphraseEngine(configuration: settings.serverConfiguration)
        let onDevice = FakeOnDevice()
        let log = EventLog()
        let selection = FakeSelection(log: log, capture: .success(makeCapture()))
        let panel = PanelModel(
            engine: engine, onDevice: onDevice, selection: selection,
            presenter: FakePresenter(log: log), clipboard: FakeClipboard(), settings: settings)
        let settingsModel = SettingsModel(
            settings: settings, engine: engine, onDevice: onDevice, registrar: FakeRegistrar())
        return Wiring(
            host: host, defaults: defaults, suiteName: suiteName, settings: settings,
            onDevice: onDevice, panel: panel, settingsModel: settingsModel,
            selection: selection)
    }

    private func session(_ w: Wiring) async {
        w.settingsModel.start()
        await w.settingsModel.waitUntilSettled()
        await w.settingsModel.checkConnection()
        w.settingsModel.setTranslationLanguage(.french)
        await w.settingsModel.waitUntilSettled()
        w.panel.hotkeyPressed()
        await w.panel.captureTask?.value
    }

    @Test func withAppleChosenNoRequestLeavesTheApp() async {
        URLProtocol.registerClass(HostRecorder.self)
        defer { URLProtocol.unregisterClass(HostRecorder.self) }
        let w = wire(source: .apple)
        defer { w.cleanup() }
        await session(w)
        w.onDevice.streams.first?.yield("Hi.")
        w.onDevice.streams.first?.finish()
        await w.panel.waitUntilIdle()

        #expect(w.onDevice.streams.count == 1)
        #expect(w.panel.state.phase == .done)
        #expect(HostRecorder.requests(to: w.host).isEmpty)
    }

    @Test func withTheServerChosenTheSameRecorderSeesRequests() async {
        URLProtocol.registerClass(HostRecorder.self)
        defer { URLProtocol.unregisterClass(HostRecorder.self) }
        let w = wire(source: .server)
        defer { w.cleanup() }
        await session(w)

        #expect(!HostRecorder.requests(to: w.host).isEmpty)
        #expect(w.onDevice.totalCalls == 0)
    }
}
