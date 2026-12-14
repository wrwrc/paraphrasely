import Foundation
import Observation
import ParaphraseKit
import SelectionKit

/// Applies settings to the engine and the hotkey, and keeps the connection status for the UI.
@MainActor @Observable
public final class SettingsModel {
    /// The stored preferences.
    public let settings: AppSettings
    /// The editor the settings window's modes section binds to.
    public let modesEditor: ModesEditorModel
    /// What the global hotkey does; ignored while a shortcut is being recorded.
    @ObservationIgnored public var onHotkey: @MainActor () -> Void

    /// Why the last address was refused, in words; nil when it was accepted.
    public private(set) var addressError: String?
    /// Why the last shortcut was refused or could not be registered, in words.
    public private(set) var hotkeyError: String?
    /// Why the stored shortcut is not registered, in words for the menu; nil when it is.
    public private(set) var hotkeyMenuNotice: String?
    /// Whether the stored shortcut is registered and so will work.
    public var isHotkeyRegistered: Bool { hotkeyMenuNotice == nil }
    /// Set by the shortcut recorder while it listens, so the hotkey does not fire meanwhile.
    public var isRecordingShortcut = false

    /// The last connection check; nil until one has finished.
    public private(set) var connection: ConnectionStatus?
    /// Whether a connection check is running.
    public private(set) var isChecking = false
    /// The chat models the server lists.
    public private(set) var models: [ServerModel] = []

    /// Whether Apple's model can be used, as the last check found; nil until one has finished.
    public private(set) var onDeviceAvailability: OnDeviceAvailability?
    /// Whether Apple's model lists the translation language; read while Apple is chosen.
    public private(set) var isTranslationLanguageListedOnDevice = true

    @ObservationIgnored private let engine: any ParaphraseService
    @ObservationIgnored private let onDevice: any OnDeviceService
    @ObservationIgnored private let registrar: any HotkeyRegistering
    /// Bumped on every configuration change, so older checks do not overwrite newer ones.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var appliedConfiguration: ServerConfiguration
    @ObservationIgnored private var pushTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    public init(
        settings: AppSettings,
        engine: any ParaphraseService,
        onDevice: any OnDeviceService,
        registrar: any HotkeyRegistering,
        onHotkey: @escaping @MainActor () -> Void = {}
    ) {
        self.settings = settings
        self.modesEditor = ModesEditorModel(settings: settings)
        self.engine = engine
        self.onDevice = onDevice
        self.registrar = registrar
        self.onHotkey = onHotkey
        self.appliedConfiguration = settings.serverConfiguration
    }

    /// Registers the stored hotkey, pushes the configuration to the engine and checks the server.
    public func start() {
        register(settings.hotkey, reportingToMenu: true)
        applyConfiguration()
    }

    /// Whether the applied server address points at this Mac.
    public var isLoopback: Bool { appliedConfiguration.isLoopback }

    /// Whether this Mac can run Apple's model at all, so the setting may offer it.
    public var canChooseOnDevice: Bool { onDevice.isSystemSupported }

    /// Why Apple's model cannot be chosen; nil when it can.
    public var onDeviceChoiceNote: String? {
        canChooseOnDevice ? nil : Messages.onDeviceUnavailable(.systemTooOld)
    }

    /// A note for the translation language when Apple is chosen and its model does not list it.
    public var translationNote: String? {
        guard settings.modelSource == .apple, !isTranslationLanguageListedOnDevice else {
            return nil
        }
        return Messages.translationNotListedOnDevice(settings.translationLanguage)
    }

    /// One line about the chosen source for the menu and the settings window.
    public var connectionSummary: String {
        switch settings.modelSource {
        case .server: Messages.connectionSummary(connection)
        case .apple: Messages.onDeviceSummary(onDeviceAvailability)
        }
    }

    /// The reason a failed check gave, when there is one; the settings window shows it under
    /// the summary.
    public var connectionDetail: String? {
        settings.modelSource == .server ? Messages.connectionDetail(connection) : nil
    }

    /// Shows a given connection state and model list without any check, for previews.
    public func showFixture(
        connection: ConnectionStatus?, models: [ServerModel], isChecking: Bool = false,
        onDeviceAvailability: OnDeviceAvailability? = nil,
        isTranslationLanguageListedOnDevice: Bool = true
    ) {
        self.onDeviceAvailability = onDeviceAvailability
        self.isTranslationLanguageListedOnDevice = isTranslationLanguageListedOnDevice
        self.connection = connection
        self.models = models
        self.isChecking = isChecking
    }

    // MARK: Changes

    /// Stores a typed server address when it parses, and applies it at once. Returns false and
    /// sets `addressError` when it does not.
    @discardableResult
    public func applyServerAddress(_ text: String) -> Bool {
        guard let url = AppSettings.parseServerAddress(text) else {
            addressError = Messages.addressHint
            return false
        }
        addressError = nil
        settings.serverAddress = url.absoluteString
        applyConfiguration()
        return true
    }

    /// Chooses where rewrites come from and refreshes for it. Returns false and stores nothing
    /// when Apple's model is chosen on a macOS that cannot run it.
    @discardableResult
    public func setModelSource(_ source: ModelSource) -> Bool {
        if source == .apple && !onDevice.isSystemSupported { return false }
        settings.modelSource = source
        applyConfiguration()
        return true
    }

    /// Chooses the model to ask for; nil means Automatic.
    public func setModelName(_ name: String?) {
        settings.modelName = name
        applyConfiguration()
    }

    /// Registers a new shortcut and stores it. On failure the old one stays and `hotkeyError`
    /// says why.
    @discardableResult
    public func setHotkey(_ hotkey: Hotkey) -> Bool {
        guard register(hotkey, reportingToMenu: false) else { return false }
        hotkeyMenuNotice = nil
        settings.hotkey = hotkey
        return true
    }

    /// Sets the mode a new capture starts with.
    public func setDefaultMode(_ id: String) {
        settings.setDefaultModeID(id)
    }

    /// Sets the language a pair mode (Translate) pairs with English; the next request uses it.
    public func setTranslationLanguage(_ language: TranslationLanguage) {
        settings.translationLanguage = language
        if settings.modelSource == .apple { refreshOnDevice() }
    }

    /// Sets whether the panel opens with the changes marked.
    public func setShowChangesByDefault(_ value: Bool) {
        settings.showChangesByDefault = value
    }

    // MARK: Connection

    /// Checks the chosen source and stores the result, unless a newer configuration was applied
    /// meanwhile. For the server that is the server under the applied configuration; for Apple's
    /// model, whether it is available.
    public func checkConnection() async {
        let started = generation
        isChecking = true
        if settings.modelSource == .apple {
            await checkOnDevice(started: started)
            return
        }
        let status = await engine.checkConnection()
        guard started == generation else { return }
        connection = status
        isChecking = false
    }

    /// Reloads the chat models the server lists; an error leaves an empty list. Does nothing
    /// while Apple's model is the source.
    public func reloadModels() async {
        guard settings.modelSource == .server else { return }
        let started = generation
        let list: [ServerModel]
        do { list = try await engine.chatModels() } catch { list = [] }
        guard started == generation else { return }
        models = list
    }

    /// Resolves once the engine has the latest configuration and the check and model reload
    /// started with it have finished.
    public func waitUntilSettled() async {
        await pushTask?.value
        await refreshTask?.value
    }

    // MARK: Private

    @discardableResult
    private func register(_ hotkey: Hotkey, reportingToMenu: Bool) -> Bool {
        do throws(HotkeyError) {
            try registrar.register(hotkey) { [weak self] in
                guard let self, !self.isRecordingShortcut else { return }
                self.onHotkey()
            }
            hotkeyError = nil
            hotkeyMenuNotice = nil
            return true
        } catch {
            hotkeyError = Messages.hotkeyFailure(error, hotkey: hotkey)
            if reportingToMenu {
                hotkeyMenuNotice = Messages.hotkeyMenuNotice(error, hotkey: hotkey)
            }
            return false
        }
    }

    /// Pushes the stored configuration to the engine (in order), then re-checks and reloads.
    private func applyConfiguration() {
        generation += 1
        let configuration = settings.serverConfiguration
        appliedConfiguration = configuration
        let previous = pushTask
        let engine = engine
        let push = Task {
            await previous?.value
            await engine.setConfiguration(configuration)
        }
        pushTask = push
        isChecking = true
        refreshTask = Task { [weak self] in
            await push.value
            await self?.refresh()
        }
    }

    private func refresh() async {
        async let check: Void = checkConnection()
        async let list: Void = reloadModels()
        _ = await (check, list)
    }

    private func checkOnDevice(started: Int) async {
        let availability = await onDevice.availability()
        let listed = await onDevice.supports(settings.translationLanguage)
        guard started == generation else { return }
        onDeviceAvailability = availability
        isTranslationLanguageListedOnDevice = listed
        isChecking = false
    }

    /// Re-reads whether Apple's model lists the translation language. An answer for a language
    /// that is no longer the chosen one, or for a source no longer chosen, is dropped.
    private func refreshOnDevice() {
        let language = settings.translationLanguage
        let previous = refreshTask
        refreshTask = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            let listed = await self.onDevice.supports(language)
            guard self.settings.modelSource == .apple, self.settings.translationLanguage == language
            else { return }
            self.isTranslationLanguageListedOnDevice = listed
        }
    }
}
