import AppKit
import ParaphraselyCore
import SelectionKit
import SwiftUI

/// The settings and onboarding windows. Both activate the app, since they need the keyboard.
@MainActor
public final class AppWindows: NSObject, NSWindowDelegate {
    private let settingsModel: SettingsModel
    private let settingsAccess = AccessibilityStatus()
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var onboardingController: NSHostingController<OnboardingView>?

    init(settingsModel: SettingsModel) {
        self.settingsModel = settingsModel
    }

    // MARK: Settings

    func showSettings() {
        let window = settingsWindow ?? makeSettingsWindow()
        settingsWindow = window
        settingsAccess.startObserving()
        if !window.isVisible { window.center() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        Task {
            await settingsModel.reloadModels()
            await settingsModel.checkConnection()
        }
    }

    private func makeSettingsWindow() -> NSWindow {
        let controller = NSHostingController(
            rootView: SettingsView(model: settingsModel, accessibility: settingsAccess))
        controller.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: controller)
        window.title = "Paraphrasely Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(controller.view.fittingSize)
        return window
    }

    // MARK: Onboarding

    func showOnboarding() {
        let view = OnboardingView(
            status: AccessibilityStatus(),
            hotkey: settingsModel.settings.hotkey.displayString,
            onClose: { [weak self] in self?.onboardingWindow?.close() })
        if let controller = onboardingController, let window = onboardingWindow {
            if !window.isVisible { controller.rootView = view }
        } else {
            let controller = NSHostingController(rootView: view)
            controller.sizingOptions = [.preferredContentSize]
            let window = NSWindow(contentViewController: controller)
            window.title = "Paraphrasely"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(controller.view.fittingSize)
            window.center()
            onboardingController = controller
            onboardingWindow = window
        }
        NSApp.activate()
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: NSWindowDelegate

    public func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === settingsWindow {
            settingsAccess.stopObserving()
        }
    }
}
