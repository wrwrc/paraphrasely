import Foundation
import ParaphraseKit
import SelectionKit
import Testing

@testable import ParaphraselyCore

@MainActor
struct LiveEngineTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PARAPHRASELY_LIVE_TEST"] == "1"))
    func realEngineParaphrasesInCompose() async {
        let log = EventLog()
        let defaultsName = "ParaphraselyCoreTests-\(UUID())"
        let defaults = UserDefaults(suiteName: defaultsName)!
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        let model = PanelModel(
            engine: ParaphraseEngine(),
            onDevice: FakeOnDevice(),
            selection: FakeSelection(log: log, capture: .failure(.nothingSelected)),
            presenter: FakePresenter(log: log),
            clipboard: FakeClipboard(),
            settings: AppSettings(defaults: defaults, preferredLanguages: ["en-US"]))

        model.hotkeyPressed()
        await model.waitUntilIdle()
        #expect(model.state.content == .compose)

        model.setComposeText(
            "The quick meeting about next quarter's budget ran longer than anyone expected, "
                + "so we agreed to continue the discussion on Friday morning.")
        model.paraphraseCompose()
        await model.waitUntilIdle()

        print("LIVE RESULT: \(model.state.result)")
        #expect(model.state.phase == .done)
        #expect(!model.state.result.isEmpty)
    }
}
