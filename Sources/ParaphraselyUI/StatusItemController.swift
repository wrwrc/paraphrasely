import AppKit
import ParaphraselyCore

/// The menu bar item and its menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private static let checkInterval: Duration = .seconds(10)

    private let settingsModel: SettingsModel
    private let onParaphrase: () -> Void
    private let onSettings: () -> Void
    private let statusItem: NSStatusItem
    private let shortcutItem = NSMenuItem()
    private let connectionItem = NSMenuItem()
    private let hotkeyNoticeItem = NSMenuItem()
    private var lastCheck: ContinuousClock.Instant?

    init(
        settingsModel: SettingsModel, onParaphrase: @escaping () -> Void,
        onSettings: @escaping () -> Void
    ) {
        self.settingsModel = settingsModel
        self.onParaphrase = onParaphrase
        self.onSettings = onSettings
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            let image = NSImage(
                systemSymbolName: "wand.and.stars", accessibilityDescription: "Paraphrasely")
            image?.isTemplate = true
            button.image = image
            button.setAccessibilityLabel("Paraphrasely")
        }

        let menu = NSMenu()
        menu.delegate = self
        shortcutItem.action = #selector(paraphrase)
        shortcutItem.target = self
        connectionItem.isEnabled = false
        hotkeyNoticeItem.isEnabled = false
        let settings = NSMenuItem(
            title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        let quit = NSMenuItem(
            title: "Quit Paraphrasely", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        menu.items = [
            shortcutItem, hotkeyNoticeItem, connectionItem, .separator(), settings,
            .separator(), quit,
        ]
        statusItem.menu = menu
        refresh()
    }

    private func refresh() {
        let hotkey = settingsModel.settings.hotkey
        let title = "Paraphrase Selection"
        hotkeyNoticeItem.title = settingsModel.hotkeyMenuNotice ?? ""
        hotkeyNoticeItem.isHidden = settingsModel.hotkeyMenuNotice == nil
        if !settingsModel.isHotkeyRegistered {
            shortcutItem.title = title
            shortcutItem.keyEquivalent = ""
            shortcutItem.keyEquivalentModifierMask = []
        } else if let shortcut = MenuShortcut(hotkey: hotkey) {
            shortcutItem.title = title
            shortcutItem.keyEquivalent = shortcut.keyEquivalent
            shortcutItem.keyEquivalentModifierMask = shortcut.modifiers
        } else {
            shortcutItem.title = "\(title) (\(hotkey.displayString))"
            shortcutItem.keyEquivalent = ""
            shortcutItem.keyEquivalentModifierMask = []
        }
        connectionItem.title = settingsModel.connectionSummary
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
    }

    func menuWillOpen(_ menu: NSMenu) {
        refresh()
        let now = ContinuousClock.now
        if let lastCheck, lastCheck.duration(to: now) < Self.checkInterval { return }
        lastCheck = now
        Task { [weak self] in
            await self?.settingsModel.checkConnection()
            self?.refresh()
        }
    }

    // MARK: Actions

    @objc private func paraphrase() {
        // The menu has closed by now and the source app is still the front app.
        Task { @MainActor [onParaphrase] in
            try? await Task.sleep(for: .milliseconds(80))
            onParaphrase()
        }
    }

    @objc private func openSettings() {
        onSettings()
    }
}
