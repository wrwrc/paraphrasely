import AppKit
import ParaphraseKit
import ParaphraselyCore
import SelectionKit

/// Writes to the general pasteboard, only when the person presses Copy.
@MainActor
final class LiveClipboard: ClipboardWriting {
    func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

/// Builds the live parts and wires them together.
@MainActor
public final class AppCoordinator {
    private let settings: AppSettings
    private let settingsModel: SettingsModel
    private let panelModel: PanelModel
    private let windows: AppWindows
    private let panelController: PanelController
    private var statusItem: StatusItemController?

    public init() {
        let settings = AppSettings()
        let engine = ParaphraseEngine(configuration: settings.serverConfiguration)
        let onDevice = OnDeviceEngine()
        let settingsModel = SettingsModel(
            settings: settings, engine: engine, onDevice: onDevice, registrar: HotkeyCenter())
        let windows = AppWindows(settingsModel: settingsModel)
        let panelController = PanelController(windows: windows)
        let panelModel = PanelModel(
            engine: engine, onDevice: onDevice, selection: SelectionService.live(),
            presenter: panelController, clipboard: LiveClipboard(), settings: settings)
        panelController.attach(panelModel)
        settingsModel.onHotkey = { [panelModel] in panelModel.hotkeyPressed() }

        self.settings = settings
        self.settingsModel = settingsModel
        self.windows = windows
        self.panelController = panelController
        self.panelModel = panelModel
    }

    /// Registers the shortcut, checks the server once, shows the menu bar item, and explains the
    /// Accessibility permission when it is missing. Never prompts.
    public func start() {
        settingsModel.start()
        statusItem = StatusItemController(
            settingsModel: settingsModel,
            onParaphrase: { [panelModel] in panelModel.hotkeyPressed() },
            onSettings: { [windows] in windows.showSettings() })
        if !AccessibilityPermission.isTrusted() {
            windows.showOnboarding()
        }
    }
}
