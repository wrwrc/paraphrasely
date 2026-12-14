import CoreGraphics
import Foundation
import ParaphraseKit
import SelectionKit

/// What the app needs from the paraphrase engine; `ParaphraseEngine` is the live one.
public protocol ParaphraseService: Sendable {
    /// Streams the cleaned paraphrase of `text` as deltas; the stream fails with an error.
    /// `translationLanguage` is used by `.translate` only.
    func paraphrase(
        _ text: String, mode: ParaphraseMode, translationLanguage: TranslationLanguage
    ) -> AsyncThrowingStream<String, Error>
    /// Replaces the server address, model and sampling the engine uses.
    func setConfiguration(_ configuration: ServerConfiguration) async
    /// Checks the server and the model choice; never throws.
    func checkConnection() async -> ConnectionStatus
    /// The models the server lists that can chat.
    func chatModels() async throws(ParaphraseError) -> [ServerModel]
}

extension ParaphraseEngine: ParaphraseService {}

/// Reads the selection of the front app and puts text back; `SelectionService` is the live one.
@MainActor public protocol SelectionProviding: AnyObject {
    /// Captures the selected text of the front app.
    func capture() async throws(CaptureError) -> Capture
    /// Puts `text` in place of the captured selection.
    func replace(_ capture: Capture, with text: String) async throws(ReplaceError) -> ReplaceMethod
}

extension SelectionService: SelectionProviding {}

/// What the panel model asks of the window layer (implemented in AppKit).
@MainActor public protocol PanelPresenting: AnyObject {
    /// Whether this app itself is the active app (its settings or onboarding window is in front).
    var isOwnAppActive: Bool { get }
    /// Shows the panel near `anchor` (AppKit global coordinates), or near the mouse when nil.
    func showPanel(near anchor: CGRect?)
    /// Orders the panel out.
    func hidePanel()
    /// Returns once key status is back with the source app after `hidePanel()`.
    func waitForSourceFocus() async
    /// Shows the window that explains and requests the Accessibility permission.
    func showOnboarding()
    /// Opens the settings window.
    func openSettings()
}

/// Puts text on the general pasteboard.
@MainActor public protocol ClipboardWriting: AnyObject {
    /// Copies `text` to the pasteboard.
    func copy(_ text: String)
}

/// Registers the one global hotkey; `HotkeyCenter` is the live one.
@MainActor public protocol HotkeyRegistering: AnyObject {
    /// The hotkey currently registered, if any.
    var hotkey: Hotkey? { get }
    /// Registers `hotkey`; on failure the previous one stays registered.
    func register(_ hotkey: Hotkey, handler: @escaping @MainActor () -> Void) throws(HotkeyError)
}

extension HotkeyCenter: HotkeyRegistering {}
