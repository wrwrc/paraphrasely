import Foundation
import Observation
import ParaphraseKit
import SelectionKit

/// The person's preferences, kept in `UserDefaults` and written on every change.
@MainActor @Observable
public final class AppSettings {
    private enum Key {
        static let serverAddress = "serverAddress"
        static let modelName = "modelName"
        static let hotkey = "hotkey"
        static let defaultMode = "defaultMode"
        static let showChangesByDefault = "showChangesByDefault"
        static let translationLanguage = "translationLanguage"
        static let modelSource = "modelSource"
    }

    /// The address of the model server, as typed (normalized when set through `SettingsModel`).
    public var serverAddress: String {
        didSet { defaults.set(serverAddress, forKey: Key.serverAddress) }
    }

    /// The model to ask for; nil means Automatic.
    public var modelName: String? {
        didSet {
            if let modelName {
                defaults.set(modelName, forKey: Key.modelName)
            } else {
                defaults.removeObject(forKey: Key.modelName)
            }
        }
    }

    /// The global shortcut.
    public var hotkey: Hotkey {
        didSet { defaults.set(try? JSONEncoder().encode(hotkey), forKey: Key.hotkey) }
    }

    /// The mode a new capture starts with.
    public var defaultMode: ParaphraseMode {
        didSet { defaults.set(defaultMode.rawValue, forKey: Key.defaultMode) }
    }

    /// Whether the panel opens with the changes marked.
    public var showChangesByDefault: Bool {
        didSet { defaults.set(showChangesByDefault, forKey: Key.showChangesByDefault) }
    }

    /// The language Translate mode pairs with English: text in it goes into English, other text
    /// goes into it.
    public var translationLanguage: TranslationLanguage {
        didSet { defaults.set(translationLanguage.rawValue, forKey: Key.translationLanguage) }
    }

    /// Where rewrites come from. Missing or unknown stored values mean the server; nothing is
    /// stored until the person picks.
    public var modelSource: ModelSource {
        didSet { defaults.set(modelSource.rawValue, forKey: Key.modelSource) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    /// Reads the stored values; anything missing or unreadable falls back to its default. The
    /// translation language falls back to the first of `preferredLanguages` that is offered, and
    /// is not stored until the person picks.
    public init(
        defaults: UserDefaults = .standard,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) {
        self.defaults = defaults
        serverAddress =
            defaults.string(forKey: Key.serverAddress)
            ?? ServerConfiguration.defaultBaseURL.absoluteString
        modelName = defaults.string(forKey: Key.modelName).flatMap { $0.isEmpty ? nil : $0 }
        hotkey =
            defaults.data(forKey: Key.hotkey)
            .flatMap { try? JSONDecoder().decode(Hotkey.self, from: $0) } ?? .defaultHotkey
        defaultMode =
            defaults.string(forKey: Key.defaultMode)
            .flatMap(ParaphraseMode.init(rawValue:)) ?? .rephrase
        showChangesByDefault = defaults.bool(forKey: Key.showChangesByDefault)
        modelSource =
            defaults.string(forKey: Key.modelSource)
            .flatMap(ModelSource.init(rawValue:)) ?? .server
        translationLanguage =
            defaults.string(forKey: Key.translationLanguage)
            .flatMap(TranslationLanguage.init(rawValue:))
            ?? TranslationLanguage.preferred(from: preferredLanguages)
    }

    /// The engine configuration the stored address and model make; the default address when the
    /// stored one does not parse.
    public var serverConfiguration: ServerConfiguration {
        ServerConfiguration(
            baseURL: Self.parseServerAddress(serverAddress) ?? ServerConfiguration.defaultBaseURL,
            modelName: modelName)
    }

    /// Parses what the person typed into the base URL the engine wants (no trailing slash, no
    /// `/v1`). A bare `host:port` is taken as http. Returns nil for anything unusable.
    public nonisolated static func parseServerAddress(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard var components = URLComponents(string: text),
            let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = components.host, !host.isEmpty,
            components.user == nil, components.password == nil
        else { return nil }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix("/v1") {
            path.removeLast(3)
            while path.hasSuffix("/") { path.removeLast() }
        }
        components.scheme = scheme
        components.path = path
        components.query = nil
        components.fragment = nil
        return components.url
    }
}
