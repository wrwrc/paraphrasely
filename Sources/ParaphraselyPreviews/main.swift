import AppKit
import ParaphraseKit
import ParaphraselyCore
import ParaphraselyUI
import SelectionKit
import SwiftUI

// Renders the views to PNG without ever putting a window on screen: the windows below are
// never ordered front or displayed, only asked to draw into a bitmap.

NSApplication.shared.setActivationPolicy(.prohibited)

let arguments = Array(CommandLine.arguments.dropFirst())
let demoMode = arguments.first == "--demo"
let outputDirectory = URL(
    fileURLWithPath: demoMode ? "build/previews" : (arguments.first ?? "build/previews"),
    isDirectory: true)
if !demoMode {
    try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
}

enum Backdrop {
    /// A neutral desktop-ish fill with a margin, so a card's edge and border show.
    case desktop
    /// The fill a real window has behind its content.
    case window
}

/// Draws `view` into a bitmap at `scale` pixels per point, in the given appearance. The window
/// that hosts it is never ordered on screen.
@MainActor
func snapshot<V: View>(
    _ view: V, appearance: NSAppearance.Name, scheme: ColorScheme, scale: CGFloat
) throws -> NSBitmapImageRep {
    let named = NSAppearance(named: appearance)
    let hosting = NSHostingView(
        rootView: view.environment(\.colorScheme, scheme)
            .environment(\.controlActiveState, .key))
    hosting.appearance = named
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 600, height: 600),
        styleMask: [.borderless], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.appearance = named
    window.contentView = hosting
    defer { window.close() }

    let size = hosting.fittingSize
    hosting.frame = NSRect(origin: .zero, size: size)
    window.setContentSize(size)
    hosting.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.15))
    hosting.layoutSubtreeIfNeeded()

    let bounds = hosting.bounds
    guard
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int((bounds.width * scale).rounded()),
            pixelsHigh: Int((bounds.height * scale).rounded()), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)
    else { throw RenderError.bitmap("snapshot") }
    rep.size = bounds.size
    hosting.cacheDisplay(in: bounds, to: rep)
    return rep
}

@MainActor
func render<V: View>(_ view: V, name: String, backdrop: Backdrop) throws {
    for (suffix, appearance, scheme) in [
        ("light", NSAppearance.Name.aqua, ColorScheme.light),
        ("dark", NSAppearance.Name.darkAqua, ColorScheme.dark),
    ] {
        let framed: AnyView
        switch backdrop {
        case .desktop:
            framed = AnyView(
                view.padding(32).background(Color(nsColor: .underPageBackgroundColor)))
        case .window:
            framed = AnyView(view.background(Color(nsColor: .windowBackgroundColor)))
        }
        let rep = try snapshot(framed, appearance: appearance, scheme: scheme, scale: 2)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw RenderError.png(name)
        }
        let file = outputDirectory.appendingPathComponent("\(name)-\(suffix).png")
        try png.write(to: file)
        print(file.path)
    }
}

enum RenderError: Error {
    case bitmap(String)
    case png(String)
}

@MainActor
func run() throws {
    let fixture = FixtureDefaults()
    defer { fixture.tearDown() }

    for (name, state) in Fixtures.panelStates() {
        let model = PanelModel.fixture(state: state, settings: fixture.settings())
        try render(PanelView(model: model), name: name, backdrop: .desktop)
    }

    let oneFixture = FixtureDefaults()
    defer { oneFixture.tearDown() }
    try render(
        PanelView(
            model: PanelModel.fixture(
                state: Fixtures.state(
                    original: Fixtures.englishOriginal, result: Fixtures.englishRevised,
                    phase: .done),
                settings: ModesFixtures.one(oneFixture))),
        name: "panel-modes-one", backdrop: .desktop)

    let manyFixture = FixtureDefaults()
    defer { manyFixture.tearDown() }
    let many = ModesFixtures.twelve(manyFixture)
    try render(
        PanelView(
            model: PanelModel.fixture(
                state: Fixtures.state(
                    original: Fixtures.englishOriginal, result: Fixtures.englishRevised,
                    phase: .done, mode: many.modes[8]),
                settings: many)),
        name: "panel-modes-many", backdrop: .desktop)

    try renderModesEditors()

    let reorderedFixture = FixtureDefaults()
    defer { reorderedFixture.tearDown() }
    let reordered = reorderedFixture.settings()
    let own = reordered.addMode().id
    reordered.updateMode(
        id: own, name: "Reply in French", instruction: "Reply in French.", outputLanguage: .free)
    reordered.moveModes(fromOffsets: IndexSet(integer: 6), toOffset: 0)
    reordered.moveModes(fromOffsets: IndexSet(integer: 7), toOffset: 3)
    try render(
        PanelView(
            model: PanelModel.fixture(
                state: Fixtures.state(
                    original: Fixtures.englishOriginal, result: Fixtures.englishRevised,
                    phase: .done, mode: reordered.modes[3]),
                settings: reordered)),
        name: "panel-modes-reordered", backdrop: .desktop)

    let gemma = ServerModel(id: "gemma-4-12B-it-qat-OptiQ-4bit")
    let local = SettingsModel(
        settings: fixture.settings(), engine: FixtureEngine(), onDevice: FixtureOnDevice(),
        registrar: FixtureRegistrar())
    local.showFixture(connection: .ready(model: gemma), models: [gemma])
    try render(
        SettingsView(model: local, accessibility: AccessibilityStatus(check: { true })),
        name: "settings", backdrop: .window)

    let remote = SettingsModel(
        settings: fixture.settings(address: "http://192.168.1.20:8000", modelName: gemma.id),
        engine: FixtureEngine(), onDevice: FixtureOnDevice(), registrar: FixtureRegistrar())
    remote.showFixture(
        connection: .unreachable(
            baseURL: URL(string: "http://192.168.1.20:8000")!,
            reason: "The request timed out."),
        models: [])
    try render(
        SettingsView(model: remote, accessibility: AccessibilityStatus(check: { false })),
        name: "settings-remote", backdrop: .window)

    let apple = SettingsModel(
        settings: fixture.settings(source: .apple, translationLanguage: .thai),
        engine: FixtureEngine(), onDevice: FixtureOnDevice(), registrar: FixtureRegistrar())
    apple.showFixture(
        connection: nil, models: [], onDeviceAvailability: .available,
        isTranslationLanguageListedOnDevice: false)
    try render(
        SettingsView(model: apple, accessibility: AccessibilityStatus(check: { true })),
        name: "settings-apple", backdrop: .window)

    let appleOff = SettingsModel(
        settings: fixture.settings(source: .apple), engine: FixtureEngine(),
        onDevice: FixtureOnDevice(), registrar: FixtureRegistrar())
    appleOff.showFixture(
        connection: nil, models: [],
        onDeviceAvailability: .unavailable(.appleIntelligenceNotEnabled))
    try render(
        SettingsView(model: appleOff, accessibility: AccessibilityStatus(check: { true })),
        name: "settings-apple-unavailable", backdrop: .window)

    let oldSystem = SettingsModel(
        settings: fixture.settings(), engine: FixtureEngine(),
        onDevice: FixtureOnDevice(isSystemSupported: false), registrar: FixtureRegistrar())
    oldSystem.showFixture(connection: .ready(model: gemma), models: [gemma])
    try render(
        SettingsView(model: oldSystem, accessibility: AccessibilityStatus(check: { true })),
        name: "settings-apple-old-system", backdrop: .window)

    try render(MenuBarIconPreview(), name: "menubar-icon", backdrop: .window)
    try render(
        OnboardingView(
            status: AccessibilityStatus(check: { false }), hotkey: "⌃⌥P", onClose: {}),
        name: "onboarding", backdrop: .window)
}

/// The modes sheet in the four states the owner meets: built-in, edited built-in, own mode
/// with a free rule, and a blank name that was rejected.
@MainActor
func renderModesEditors() throws {
    var suites: [FixtureDefaults] = []
    defer { for suite in suites { suite.tearDown() } }
    func editor(_ prepare: (ModesEditorModel) -> Void) -> ModesEditorView {
        let defaults = FixtureDefaults()
        suites.append(defaults)
        let model = ModesEditorModel(settings: defaults.settings())
        prepare(model)
        return ModesEditorView(model: model)
    }
    try render(editor { $0.select("formal") }, name: "modes-editor-builtin", backdrop: .window)
    try render(
        editor {
            $0.select("formal")
            $0.setInstruction("Rewrite the text in a formal register, as for a client.")
        }, name: "modes-editor-modified", backdrop: .window)
    try render(
        editor {
            $0.add()
            $0.setName("Reply in French")
            $0.setInstruction("Write the text as a short reply in French.")
            $0.setOutputLanguage(.free)
        }, name: "modes-editor-custom", backdrop: .window)
    try render(
        editor {
            $0.add()
            $0.setName("Reply in French")
            $0.setInstruction("Reply in French.")
            while $0.canMoveUp { $0.moveSelectedUp() }
            $0.moveSelectedDown()
            $0.moveSelectedUp()
        }, name: "modes-editor-reordered", backdrop: .window)
    try render(
        editor {
            $0.select("formal")
            $0.setName("   ")
        }, name: "modes-editor-blank", backdrop: .window)
    try render(
        editor {
            $0.select("formal")
            $0.setInstruction("")
        }, name: "modes-editor-instruction-problem", backdrop: .window)
}

do {
    if demoMode {
        try runDemo(arguments: Array(arguments.dropFirst()))
    } else {
        try run()
    }
} catch {
    FileHandle.standardError.write(Data("paraphrasely-previews: \(error)\n".utf8))
    exit(1)
}
