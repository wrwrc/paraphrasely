import Foundation
import ParaphraseKit
import SelectionKit
import Testing

@testable import ParaphraselyCore

@MainActor
struct SettingsTests {
    private func suite() -> (UserDefaults, String) {
        let name = "ParaphraselyCoreTests-\(UUID())"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test func defaultsAreExact() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        #expect(settings.serverAddress == "http://127.0.0.1:8000")
        #expect(settings.modelName == nil)
        #expect(settings.hotkey == Hotkey.defaultHotkey)
        #expect(settings.defaultMode == .rephrase)
        #expect(!settings.showChangesByDefault)
        #expect(settings.serverConfiguration.baseURL == ServerConfiguration.defaultBaseURL)
        #expect(settings.serverConfiguration.modelName == nil)
    }

    @Test func everyValueRoundTrips() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        let hotkey = Hotkey(keyCode: 0x60, modifiers: [.command, .shift])
        settings.serverAddress = "https://example.com:9000"
        settings.modelName = "my-model"
        settings.hotkey = hotkey
        settings.defaultModeID = ParaphraseMode.fixGrammar.id
        settings.showChangesByDefault = true

        let fresh = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        #expect(fresh.serverAddress == "https://example.com:9000")
        #expect(fresh.modelName == "my-model")
        #expect(fresh.hotkey == hotkey)
        #expect(fresh.defaultMode == .fixGrammar)
        #expect(fresh.showChangesByDefault)
        #expect(fresh.serverConfiguration.baseURL.absoluteString == "https://example.com:9000")
        #expect(fresh.serverConfiguration.modelName == "my-model")

        settings.modelName = nil
        #expect(AppSettings(defaults: defaults, preferredLanguages: ["en-US"]).modelName == nil)
    }

    @Test func unreadableStoredValuesFallBackToDefaults() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(Data("junk".utf8), forKey: "hotkey")
        defaults.set("nonsense", forKey: "defaultMode")
        defaults.set("ftp://nope", forKey: "serverAddress")
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        #expect(settings.hotkey == Hotkey.defaultHotkey)
        #expect(settings.defaultMode == .rephrase)
        #expect(settings.serverConfiguration.baseURL == ServerConfiguration.defaultBaseURL)
    }

    @Test(arguments: [
        ("http://127.0.0.1:8000", "http://127.0.0.1:8000"),
        ("  http://127.0.0.1:8000/  ", "http://127.0.0.1:8000"),
        ("http://127.0.0.1:8000/v1", "http://127.0.0.1:8000"),
        ("http://127.0.0.1:8000/v1/", "http://127.0.0.1:8000"),
        ("127.0.0.1:8000", "http://127.0.0.1:8000"),
        ("localhost", "http://localhost"),
        ("https://example.com", "https://example.com"),
        ("HTTPS://Example.com:8443/proxy/v1", "https://Example.com:8443/proxy"),
        ("http://[::1]:8000", "http://[::1]:8000"),
    ])
    func parsesAddresses(input: String, expected: String) {
        #expect(AppSettings.parseServerAddress(input)?.absoluteString == expected)
    }

    @Test(arguments: [
        "", "   ", "ftp://example.com", "file:///tmp/x", "http://", "http:///path",
        "://nohost", "http://exa mple.com", "http://user:pw@example.com", "ws://x:1",
    ])
    func rejectsAddresses(input: String) {
        #expect(AppSettings.parseServerAddress(input) == nil)
    }

    // MARK: SettingsModel

    @Test func invalidAddressKeepsTheOldOneAndSaysWhatToDo() async {
        let h = Harness()
        defer { h.cleanup() }
        #expect(!h.settingsModel.applyServerAddress("ftp://nope"))
        #expect(h.settings.serverAddress == "http://127.0.0.1:8000")
        #expect(h.settingsModel.addressError == "Enter an address like http://127.0.0.1:8000.")
        await h.settingsModel.waitUntilSettled()
        #expect(h.engine.configurations.isEmpty)

        #expect(h.settingsModel.applyServerAddress("localhost:9000/v1/"))
        #expect(h.settingsModel.addressError == nil)
        #expect(h.settings.serverAddress == "http://localhost:9000")
        await h.settingsModel.waitUntilSettled()
    }

    @Test func validAddressReachesTheEngineThenRechecks() async {
        let h = Harness()
        defer { h.cleanup() }
        h.engine.models = [ServerModel(id: "chatty")]
        h.engine.checkResult = .ready(model: ServerModel(id: "chatty"))
        #expect(h.settingsModel.applyServerAddress("https://example.com:9000"))
        await h.settingsModel.waitUntilSettled()

        #expect(h.engine.configurations.count == 1)
        #expect(h.engine.configurations[0].baseURL.absoluteString == "https://example.com:9000")
        #expect(h.engine.checkCount == 1)
        #expect(h.settingsModel.connection == .ready(model: ServerModel(id: "chatty")))
        #expect(h.settingsModel.connectionSummary == "Connected: chatty")
        #expect(h.settingsModel.models == [ServerModel(id: "chatty")])
        #expect(!h.settingsModel.isChecking)
        #expect(!h.settingsModel.isLoopback)
    }

    @Test func modelNameReachesTheEngine() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settingsModel.setModelName("other")
        await h.settingsModel.waitUntilSettled()
        #expect(h.settings.modelName == "other")
        #expect(h.engine.configurations.last?.modelName == "other")
        h.settingsModel.setModelName(nil)
        await h.settingsModel.waitUntilSettled()
        #expect(h.engine.configurations.last?.modelName == nil)
        #expect(h.engine.configurations.count == 2)
        #expect(h.engine.checkCount == 2)
    }

    @Test func startRegistersTheStoredHotkeyAndPushesTheConfiguration() async {
        let h = Harness()
        defer { h.cleanup() }
        let stored = Hotkey(keyCode: 0x0F, modifiers: [.control, .option])
        h.settings.hotkey = stored
        var pressed = 0
        h.settingsModel.onHotkey = { pressed += 1 }
        h.settingsModel.start()
        await h.settingsModel.waitUntilSettled()
        #expect(h.registrar.hotkey == stored)
        #expect(h.settingsModel.hotkeyError == nil)
        #expect(h.engine.configurations.count == 1)
        #expect(h.settingsModel.isLoopback)

        h.registrar.press()
        #expect(pressed == 1)
        h.settingsModel.isRecordingShortcut = true
        h.registrar.press()
        #expect(pressed == 1)
        h.settingsModel.isRecordingShortcut = false
        h.registrar.press()
        #expect(pressed == 2)
    }

    @Test func startKeepsTheErrorWhenRegistrationFails() async {
        let h = Harness()
        defer { h.cleanup() }
        h.registrar.error = .alreadyTaken
        h.settingsModel.start()
        await h.settingsModel.waitUntilSettled()
        #expect(h.registrar.hotkey == nil)
        #expect(
            h.settingsModel.hotkeyError
                == "⌃⌥P is already used by another app or by macOS. Choose another.")
        #expect(h.engine.configurations.count == 1)
    }

    @Test func setHotkeyRegistersAndStores() {
        let h = Harness()
        defer { h.cleanup() }
        let hotkey = Hotkey(keyCode: 0x07, modifiers: [.control, .option])
        #expect(h.settingsModel.setHotkey(hotkey))
        #expect(h.registrar.hotkey == hotkey)
        #expect(h.settings.hotkey == hotkey)
        #expect(AppSettings(defaults: h.defaults, preferredLanguages: ["en-US"]).hotkey == hotkey)
        #expect(h.settingsModel.hotkeyError == nil)
    }

    @Test func rejectedHotkeysKeepTheOldOneAndExplain() {
        let h = Harness()
        defer { h.cleanup() }
        let candidate = Hotkey(keyCode: 0x07, modifiers: [.control, .option])

        h.registrar.error = .alreadyTaken
        #expect(!h.settingsModel.setHotkey(candidate))
        #expect(h.settings.hotkey == Hotkey.defaultHotkey)
        #expect(
            h.settingsModel.hotkeyError
                == "⌃⌥X is already used by another app or by macOS. Choose another.")

        h.registrar.error = .invalid
        #expect(!h.settingsModel.setHotkey(Hotkey(keyCode: 0x07, modifiers: [.shift])))
        #expect(h.settings.hotkey == Hotkey.defaultHotkey)
        #expect(
            h.settingsModel.hotkeyError
                == "Use at least one of ⌃, ⌥ or ⌘, or a function key.")

        h.registrar.error = .registrationFailed(-9878)
        #expect(!h.settingsModel.setHotkey(candidate))
        #expect(h.settingsModel.hotkeyError == "macOS refused the shortcut (error -9878).")
        #expect(
            AppSettings(defaults: h.defaults, preferredLanguages: ["en-US"]).hotkey
                == Hotkey.defaultHotkey)

        h.registrar.error = nil
        #expect(h.settingsModel.setHotkey(candidate))
        #expect(h.settingsModel.hotkeyError == nil)
    }

    @Test func modeAndShowChangesAreStored() {
        let h = Harness()
        defer { h.cleanup() }
        h.settingsModel.setDefaultMode("casual")
        h.settingsModel.setShowChangesByDefault(true)
        let fresh = AppSettings(defaults: h.defaults, preferredLanguages: ["en-US"])
        #expect(fresh.defaultMode == .casual)
        #expect(fresh.showChangesByDefault)
    }

    @Test func aStaleCheckDoesNotOverwriteANewerOne() async {
        let h = Harness()
        defer { h.cleanup() }
        let old = ConnectionStatus.unreachable(
            baseURL: ServerConfiguration.defaultBaseURL, reason: "old")
        let new = ConnectionStatus.ready(model: ServerModel(id: "new"))
        h.engine.gateChecks = true

        let stale = Task { await h.settingsModel.checkConnection() }
        await eventually { h.engine.pendingChecks == 1 }
        h.settingsModel.setModelName("new")
        await eventually { h.engine.pendingChecks == 2 }

        h.engine.resolveCheck(1, with: new)
        await eventually { h.settingsModel.connection == new }
        h.engine.resolveCheck(0, with: old)
        await stale.value
        await h.settingsModel.waitUntilSettled()

        #expect(h.settingsModel.connection == new)
        #expect(!h.settingsModel.isChecking)
    }

    @Test func connectionSummariesArePlain() {
        let url = URL(string: "http://127.0.0.1:8000")!
        #expect(Messages.connectionSummary(nil) == "Not checked yet")
        #expect(
            Messages.connectionSummary(.unreachable(baseURL: url, reason: "x"))
                == "Can't reach the server at http://127.0.0.1:8000")
        #expect(
            Messages.connectionSummary(.modelNotOffered(requested: "m", offered: []))
                == "The server doesn't offer m")
        #expect(
            Messages.connectionSummary(.noChatModel(offered: []))
                == "The server offers no chat model")
    }

    @Test func fixtureShowsGivenStateWithoutChecking() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let engine = FakeEngine()
        let model = SettingsModel(
            settings: AppSettings(defaults: defaults, preferredLanguages: ["en-US"]),
            engine: engine, onDevice: FakeOnDevice(), registrar: FakeRegistrar())
        let list = [ServerModel(id: "m1"), ServerModel(id: "m2")]
        model.showFixture(connection: .ready(model: list[0]), models: list, isChecking: true)
        #expect(model.connection == .ready(model: list[0]))
        #expect(model.models == list)
        #expect(model.isChecking)
        #expect(model.connectionSummary == "Connected: m1")
        #expect(engine.checkCount == 0)
    }

    @Test func launchFailureIsVisibleInTheMenuUntilAShortcutRegisters() async {
        let h = Harness()
        defer { h.cleanup() }
        h.registrar.error = .alreadyTaken
        h.settingsModel.start()
        await h.settingsModel.waitUntilSettled()
        #expect(!h.settingsModel.isHotkeyRegistered)
        #expect(
            h.settingsModel.hotkeyMenuNotice
                == "⌃⌥P is used by another app. Choose another in Settings.")

        let other = Hotkey(keyCode: 0x60, modifiers: [.command, .shift])
        h.registrar.error = .invalid
        #expect(!h.settingsModel.setHotkey(other))
        #expect(!h.settingsModel.isHotkeyRegistered)

        h.registrar.error = nil
        #expect(h.settingsModel.setHotkey(other))
        #expect(h.settingsModel.isHotkeyRegistered)
        #expect(h.settingsModel.hotkeyMenuNotice == nil)
    }

    @Test func aRefusedNewShortcutDoesNotMarkTheWorkingOneBroken() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settingsModel.start()
        await h.settingsModel.waitUntilSettled()
        h.registrar.error = .alreadyTaken
        #expect(!h.settingsModel.setHotkey(Hotkey(keyCode: 0x60, modifiers: [.command])))
        #expect(h.settingsModel.isHotkeyRegistered)
        #expect(h.settingsModel.hotkeyMenuNotice == nil)
    }

    @Test func menuNoticesNameTheShortcutAndTheWay() {
        let key = Hotkey.defaultHotkey
        #expect(
            Messages.hotkeyMenuNotice(.invalid, hotkey: key)
                == "⌃⌥P can't be used as a shortcut. Choose another in Settings.")
        #expect(
            Messages.hotkeyMenuNotice(.registrationFailed(-9878), hotkey: key)
                == "macOS refused ⌃⌥P (error -9878). Choose another in Settings.")
    }

    @Test func connectionDetailCarriesTheReason() {
        let url = URL(string: "http://127.0.0.1:8000")!
        let down = ConnectionStatus.unreachable(baseURL: url, reason: "HTTP 401: no key")
        #expect(Messages.connectionDetail(down) == "HTTP 401: no key")
        #expect(Messages.connectionDetail(.unreachable(baseURL: url, reason: "")) == nil)
        #expect(Messages.connectionDetail(.noChatModel(offered: [])) == nil)
        #expect(Messages.connectionDetail(nil) == nil)
    }

    // MARK: Translation language

    @Test(arguments: [
        (["en-US"], TranslationLanguage.traditionalChinese),
        (["en-US", "ja-JP"], TranslationLanguage.japanese),
    ])
    func translationLanguageDefaultsFromPreferredLanguages(
        preferred: [String], expected: TranslationLanguage
    ) {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults, preferredLanguages: preferred)
        #expect(settings.translationLanguage == expected)
        #expect(defaults.object(forKey: "translationLanguage") == nil)
    }

    @Test func storedTranslationLanguageBeatsPreferredLanguages() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("de", forKey: "translationLanguage")
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["ja-JP"])
        #expect(settings.translationLanguage == .german)
    }

    @Test func storedPickBeatsPreferredLanguage() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("fr", forKey: "translationLanguage")
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["ja-JP"])
        #expect(settings.translationLanguage == .french)
    }

    @Test func pickSurvivesAChangeOfPreferredLanguages() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let model = SettingsModel(
            settings: AppSettings(defaults: defaults, preferredLanguages: ["ja-JP"]),
            engine: FakeEngine(), onDevice: FakeOnDevice(), registrar: FakeRegistrar())
        model.setTranslationLanguage(.french)
        let fresh = AppSettings(defaults: defaults, preferredLanguages: ["ko-KR"])
        #expect(fresh.translationLanguage == .french)
    }

    @Test func pickEqualToTheCurrentDefaultIsStored() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["ja-JP"])
        #expect(settings.translationLanguage == .japanese)
        let model = SettingsModel(
            settings: settings, engine: FakeEngine(), onDevice: FakeOnDevice(),
            registrar: FakeRegistrar())
        model.setTranslationLanguage(.japanese)
        #expect(defaults.object(forKey: "translationLanguage") as? String == "ja")
        let fresh = AppSettings(defaults: defaults, preferredLanguages: ["ko-KR"])
        #expect(fresh.translationLanguage == .japanese)
    }

    @Test func translationLanguageRoundTripsAsItsTag() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        settings.translationLanguage = .japanese
        #expect(defaults.object(forKey: "translationLanguage") as? String == "ja")
        #expect(
            AppSettings(defaults: defaults, preferredLanguages: ["en-US"]).translationLanguage
                == .japanese)
    }

    @Test func unknownTranslationLanguageFallsBackWithoutWritingBack() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("klingon", forKey: "translationLanguage")
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["fr-FR"])
        #expect(settings.translationLanguage == .french)
        #expect(defaults.object(forKey: "translationLanguage") as? String == "klingon")
    }

    @Test func translateDefaultModeRoundTrips() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        AppSettings(defaults: defaults, preferredLanguages: ["en-US"]).setDefaultModeID("translate")
        #expect(defaults.object(forKey: "defaultMode") as? String == "translate")
        #expect(
            AppSettings(defaults: defaults, preferredLanguages: ["en-US"]).defaultMode == .translate
        )
    }

    @Test func settingTheTranslationLanguageLeavesTheEngineAlone() async {
        let h = Harness()
        defer { h.cleanup() }
        h.settingsModel.setTranslationLanguage(.german)
        await h.settingsModel.waitUntilSettled()
        #expect(h.settings.translationLanguage == .german)
        #expect(h.defaults.object(forKey: "translationLanguage") as? String == "de")
        #expect(h.engine.configurations.isEmpty)
        #expect(h.engine.checkCount == 0)
    }
}
