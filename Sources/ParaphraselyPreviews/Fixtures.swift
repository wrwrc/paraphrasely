import Foundation
import ParaphraseKit
import ParaphraselyCore
import SelectionKit

/// A paraphrase engine that answers with canned values and never touches the network.
struct FixtureEngine: ParaphraseService {
    func paraphrase(
        _ text: String, mode: ParaphraseMode, translationLanguage: TranslationLanguage
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish() }
    }
    func setConfiguration(_ configuration: ServerConfiguration) async {}
    func checkConnection() async -> ConnectionStatus { .noChatModel(offered: []) }
    func chatModels() async throws(ParaphraseError) -> [ServerModel] { [] }
}

/// An on-device service that answers with canned values and never touches a model.
struct FixtureOnDevice: OnDeviceService {
    var isSystemSupported = true
    func availability() async -> OnDeviceAvailability { .available }
    func supports(_ language: TranslationLanguage) async -> Bool { true }
    func paraphrase(
        _ text: String, mode: ParaphraseMode, translationLanguage: TranslationLanguage
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

/// A registrar that accepts every shortcut and registers nothing.
@MainActor final class FixtureRegistrar: HotkeyRegistering {
    private(set) var hotkey: Hotkey?
    func register(_ hotkey: Hotkey, handler: @escaping @MainActor () -> Void) throws(HotkeyError) {
        self.hotkey = hotkey
    }
}

/// Settings on a throwaway defaults suite, removed by `tearDown`.
@MainActor final class FixtureDefaults {
    private let name = "ParaphraselyPreviews-\(UUID().uuidString)"
    let defaults: UserDefaults

    init() { defaults = UserDefaults(suiteName: name)! }

    func tearDown() { defaults.removePersistentDomain(forName: name) }

    func settings(
        address: String? = nil, modelName: String? = nil, source: ModelSource = .server,
        translationLanguage: TranslationLanguage? = nil
    ) -> AppSettings {
        let settings = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
        settings.modelSource = source
        if let translationLanguage { settings.translationLanguage = translationLanguage }
        if let address { settings.serverAddress = address }
        settings.modelName = modelName
        return settings
    }
}

/// Settings and models for the modes previews, each on its own throwaway suite.
@MainActor enum ModesFixtures {
    /// Names at the 30-character cap, one of them as wide as a name can be.
    static let longNames = [
        "Make it sound like a press release",
        String(repeating: "W", count: 30),
        String(repeating: "漢", count: 30),
        "Plain language for a customer",
        "Summarize in one sentence",
    ]

    /// The seven defaults and five of the person's own, some with 30-character names.
    static func twelve(_ fixture: FixtureDefaults) -> AppSettings {
        let settings = fixture.settings()
        for name in longNames {
            let id = settings.addMode().id
            settings.updateMode(
                id: id, name: String(name.prefix(ParaphraseMode.maxNameLength)),
                instruction: "Rewrite the text. Keep its meaning.", outputLanguage: .keep)
        }
        return settings
    }

    /// Only the Rephrase mode is left.
    static func one(_ fixture: FixtureDefaults) -> AppSettings {
        let settings = fixture.settings()
        for mode in settings.modes where mode.id != ParaphraseMode.rephrase.id {
            settings.deleteMode(id: mode.id)
        }
        return settings
    }
}

@MainActor enum Fixtures {
    static let source = SourceApp(pid: 1, bundleIdentifier: "com.apple.Notes", name: "Notes")

    static func capture(_ text: String) -> Capture {
        Capture(
            text: text, source: source, element: nil, selectedRange: nil, bounds: nil,
            method: .accessibility)
    }

    static let englishOriginal =
        "The meeting have been moved to thursday because several of the team members is not "
        + "available."
    static let englishRevised =
        "The meeting has been moved to Thursday because several team members are not available."
    static let chineseOriginal = "我們明天的會議因為很多人沒有空所以要改到星期四。"
    static let chineseRevised = "由於多位成員無法出席，明天的會議將改至星期四舉行。"

    static func state(
        original: String, result: String, phase: PanelPhase, mode: ParaphraseMode = .rephrase,
        showChanges: Bool = false
    ) -> PanelState {
        var state = PanelState()
        state.isVisible = true
        state.content = .capture(capture(original))
        state.original = original
        state.result = result
        state.phase = phase
        state.mode = mode
        state.showChanges = showChanges
        return state
    }

    static func panelStates() -> [(name: String, state: PanelState)] {
        var compose = PanelState()
        compose.isVisible = true
        compose.content = .compose
        compose.composeText = "pls send me the report by friday, i need it for the board meeting"
        compose.original = compose.composeText
        compose.result = "Please send me the report by Friday; I need it for the board meeting."
        compose.phase = .done
        compose.mode = .formal

        var failed = state(original: englishOriginal, result: "", phase: .idle)
        failed.phase = .failed(
            PanelIssue(
                message: "Can't reach the model server at http://127.0.0.1:8000. "
                    + "Check that it is running, or change the address in Settings.",
                actions: [.tryAgain, .openSettings]))

        var appleOff = state(original: englishOriginal, result: "", phase: .idle)
        appleOff.phase = .failed(
            PanelIssue(
                message: "Apple Intelligence is turned off. "
                    + "Turn it on in System Settings > Apple Intelligence & Siri.",
                actions: [.openSettings]))

        return [
            (
                "panel-streaming",
                state(
                    original: englishOriginal,
                    result: "The meeting has been moved to Thursday because several",
                    phase: .streaming)
            ),
            (
                "panel-done",
                state(original: englishOriginal, result: englishRevised, phase: .done)
            ),
            (
                "panel-diff-en",
                state(
                    original: englishOriginal, result: englishRevised, phase: .done,
                    showChanges: true)
            ),
            (
                "panel-diff-zh",
                state(
                    original: chineseOriginal, result: chineseRevised, phase: .done,
                    mode: .formal, showChanges: true)
            ),
            (
                "panel-translate-zh-en",
                state(
                    original: "我們明天下午三點開會，請把簡報先寄給我。",
                    result:
                        "We have a meeting tomorrow at 3 p.m.; please send me the slides first.",
                    phase: .done, mode: .translate, showChanges: true)
            ),
            (
                "panel-translate-en-zh",
                state(
                    original: "Could you send me the slides before tomorrow's meeting?",
                    result: "可以請你在明天開會前，先把簡報寄給我嗎？",
                    phase: .done, mode: .translate)
            ),
            ("panel-compose", compose),
            ("panel-error-unreachable", failed),
            ("panel-error-apple-off", appleOff),
            (
                "panel-truncated",
                state(
                    original: englishOriginal,
                    result: "The meeting has been rescheduled to Thursday, since a number of "
                        + "team members will not be able to attend, and everyone who",
                    phase: .truncated, mode: .longer)
            ),
        ]
    }
}
