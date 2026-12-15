import AppKit
import ParaphraselyCore
import SwiftUI

/// `--demo <output dir> [--frames <dir>] [--scale <n>]`: renders the README's animated demo, a
/// document with a sentence selected, the panel rewriting it and the rewrite put in its place,
/// once per appearance. Every frame is drawn off-screen with the app's own `PanelView`.
@MainActor
func runDemo(arguments: [String]) throws {
    guard let output = arguments.first else {
        throw DemoError.usage
    }
    var framesDirectory: URL?
    var scale: CGFloat = 2
    var rest = arguments.dropFirst()
    while let option = rest.popFirst() {
        guard let value = rest.popFirst() else { throw DemoError.usage }
        switch option {
        case "--frames": framesDirectory = URL(fileURLWithPath: value, isDirectory: true)
        case "--scale": scale = CGFloat(Double(value) ?? 2)
        default: throw DemoError.usage
        }
    }
    let outputDirectory = URL(fileURLWithPath: output, isDirectory: true)
    try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
    if let framesDirectory {
        try FileManager.default.createDirectory(
            at: framesDirectory, withIntermediateDirectories: true)
    }

    let fixture = FixtureDefaults()
    defer { fixture.tearDown() }
    let settings = fixture.settings()
    let sentence = Fixtures.englishOriginal
    let revised = Fixtures.englishRevised
    let frames = storyboard(sentence: sentence, revised: revised)
    let models = frames.map { frame in
        frame.panel.map { PanelModel.fixture(state: $0, settings: settings) }
    }
    let geometry = DemoGeometry(
        frames: frames, models: models, sentence: sentence, settings: settings)

    for (suffix, appearance, scheme) in [
        ("light", NSAppearance.Name.aqua, ColorScheme.light),
        ("dark", NSAppearance.Name.darkAqua, ColorScheme.dark),
    ] {
        var gif: [GIFWriter.Frame] = []
        for (index, frame) in frames.enumerated() {
            let canvas = DemoCanvas(
                geometry: geometry, frame: frame, model: models[index],
                panelFrame: geometry.panelFrames[index], sentence: sentence, revised: revised)
            let rep = try snapshot(canvas, appearance: appearance, scheme: scheme, scale: scale)
            guard let image = rep.cgImage else { throw RenderError.bitmap(frame.beat) }
            gif.append(GIFWriter.Frame(image: image, delay: frame.delay))
            if let framesDirectory {
                let name = String(format: "%@-%02d-%@.png", suffix, index + 1, frame.beat)
                guard let png = rep.representation(using: .png, properties: [:]) else {
                    throw RenderError.png(name)
                }
                try png.write(to: framesDirectory.appendingPathComponent(name))
            }
        }
        let file = outputDirectory.appendingPathComponent("demo-\(suffix).gif")
        try GIFWriter.write(gif, to: file)
        let total = frames.reduce(0) { $0 + $1.delay }
        print(
            "\(file.path): \(gif.count) frames, \(total) s, "
                + "\(gif[0].image.width) x \(gif[0].image.height) px")
    }
}

enum DemoError: Error, CustomStringConvertible {
    case usage
    var description: String {
        "usage: paraphrasely-previews --demo <output dir> [--frames <dir>] [--scale <n>]"
    }
}

/// The story: the sentence is selected, the shortcut is pressed, the panel streams the rewrite,
/// shows what changed, and Return puts the rewrite in. A hold is one frame with a long delay.
@MainActor
func storyboard(sentence: String, revised: String) -> [DemoFrame] {
    let total = sentence.split(separator: " ").count
    let revisedTotal = revised.split(separator: " ").count
    func state(
        _ result: String, _ phase: PanelPhase, showChanges: Bool = false
    ) -> PanelState {
        Fixtures.state(
            original: sentence, result: result, phase: phase, showChanges: showChanges)
    }
    var frames = [DemoFrame(beat: "rest", delay: 1.0)]
    for count in [4, 7, 10, 13] {
        frames.append(DemoFrame(beat: "selecting-\(count)", delay: 0.12, selectedWords: count))
    }
    let selected = DemoFrame(beat: "selected", delay: 0.5, selectedWords: total)
    frames.append(selected)
    frames.append(withKeys(selected, "shortcut", 0.8, .shortcut))
    frames.append(withPanel(selected, "loading", 0.5, state("", .streaming)))
    for count in stride(from: 2, to: revisedTotal, by: 2) {
        frames.append(
            withPanel(
                selected, "streaming-\(count)", 0.2,
                state(DemoDocument.words(revised, count), .streaming)))
    }
    frames.append(withPanel(selected, "done", 1.5, state(revised, .done)))
    let changes = state(revised, .done, showChanges: true)
    frames.append(withPanel(selected, "changes", 3.0, changes))
    var returnKey = withPanel(selected, "return", 0.7, changes)
    returnKey.keys = .returnKey
    frames.append(returnKey)
    frames.append(DemoFrame(beat: "replaced", delay: 2.0, replaced: true))
    return frames
}

private func withKeys(
    _ frame: DemoFrame, _ beat: String, _ delay: Double, _ keys: DemoFrame.Keys
) -> DemoFrame {
    DemoFrame(
        beat: beat, delay: delay, selectedWords: frame.selectedWords, panel: frame.panel,
        keys: keys)
}

private func withPanel(
    _ frame: DemoFrame, _ beat: String, _ delay: Double, _ panel: PanelState
) -> DemoFrame {
    DemoFrame(
        beat: beat, delay: delay, selectedWords: frame.selectedWords, panel: panel)
}
