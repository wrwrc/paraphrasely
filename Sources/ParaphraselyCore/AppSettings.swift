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
        static let modes = "modes"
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

    /// The modes, with the person's changes to them. Written on every change, and removed once
    /// the list equals the defaults again.
    public private(set) var modeList: ModeList {
        didSet {
            if let data = modeList.encoded() {
                defaults.set(data, forKey: Key.modes)
            } else {
                defaults.removeObject(forKey: Key.modes)
            }
        }
    }

    /// The modes in order, never empty.
    public var modes: [ParaphraseMode] { modeList.modes }

    /// The id of the mode a new capture starts with; always the id of a mode in the list.
    public var defaultModeID: String {
        didSet { defaults.set(defaultModeID, forKey: Key.defaultMode) }
    }

    /// The mode a new capture starts with: the one `defaultModeID` names, else the first.
    public var defaultMode: ParaphraseMode {
        let modes = modes
        return modes.first { $0.id == defaultModeID } ?? modes[0]
    }

    /// Whether the panel opens with the changes marked.
    public var showChangesByDefault: Bool {
        didSet { defaults.set(showChangesByDefault, forKey: Key.showChangesByDefault) }
    }

    /// The language a pair mode (Translate) pairs with English: text in it goes into English,
    /// other text goes into it.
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
        let list = ModeList(data: defaults.data(forKey: Key.modes))
        modeList = list
        let modes = list.modes
        let stored = defaults.string(forKey: Key.defaultMode) ?? ParaphraseMode.rephrase.id
        defaultModeID = modes.contains { $0.id == stored } ? stored : modes[0].id
        showChangesByDefault = defaults.bool(forKey: Key.showChangesByDefault)
        modelSource =
            defaults.string(forKey: Key.modelSource)
            .flatMap(ModelSource.init(rawValue:)) ?? .server
        translationLanguage =
            defaults.string(forKey: Key.translationLanguage)
            .flatMap(TranslationLanguage.init(rawValue:))
            ?? TranslationLanguage.preferred(from: preferredLanguages)
    }

    // MARK: Modes

    /// Adds a mode at the end and returns it.
    @discardableResult
    public func addMode(id: String = UUID().uuidString) -> ParaphraseMode {
        changeModes { $0.add(id: id) }
    }

    /// Stores an edit of a mode; returns what is wrong when it is not valid, and then nothing
    /// changes.
    @discardableResult
    public func updateMode(
        id: String, name: String, instruction: String,
        outputLanguage: ParaphraseMode.OutputLanguage
    ) -> ParaphraseMode.Problem? {
        changeModes {
            $0.update(
                id: id, name: name, instruction: instruction, outputLanguage: outputLanguage)
        }
    }

    /// Deletes a mode; false for the last mode and for an unknown id. Deleting the default mode
    /// makes the first remaining mode the default.
    @discardableResult
    public func deleteMode(id: String) -> Bool {
        changeModes { $0.delete(id: id) }
    }

    /// Moves modes with SwiftUI's `onMove` meaning; changes only the order.
    public func moveModes(fromOffsets offsets: IndexSet, toOffset: Int) {
        changeModes { $0.move(fromOffsets: offsets, toOffset: toOffset) }
    }

    /// Puts a built-in mode back to its default text and rule.
    public func resetMode(id: String) {
        changeModes { $0.reset(id: id) }
    }

    /// Puts back the seven built-ins and removes the person's own modes.
    public func restoreDefaultModes() {
        changeModes { $0.restoreDefaults() }
    }

    /// Makes `id` the default mode when it names a mode in the list.
    public func setDefaultModeID(_ id: String) {
        guard modeList.mode(id: id) != nil else { return }
        defaultModeID = id
    }

    /// Applies `change` to the list, writes it once, and keeps the default valid.
    private func changeModes<Result>(_ change: (inout ModeList) -> Result) -> Result {
        var list = modeList
        let result = change(&list)
        if list != modeList { modeList = list }
        if list.mode(id: defaultModeID) == nil { defaultModeID = list.modes[0].id }
        return result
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
