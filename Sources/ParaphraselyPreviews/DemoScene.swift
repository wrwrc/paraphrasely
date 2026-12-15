import AppKit
import ParaphraselyCore
import ParaphraselyUI
import SwiftUI

/// What the document and the keycaps show in one frame of the demo.
struct DemoFrame {
    enum Keys { case none, shortcut, returnKey }

    let beat: String
    let delay: Double
    /// How many words of the sentence are selected; nil when none is.
    var selectedWords: Int?
    /// The sentence is replaced by the rewrite.
    var replaced = false
    var panel: PanelState?
    var keys = Keys.none
}

/// The document's words, and how they are laid out with TextKit.
@MainActor
enum DemoDocument {
    static let before = "Hi all, a quick update on the launch plan. "
    static let after =
        " The agenda stays the same, and the slides are in the shared folder. "
        + "Please send any questions by Wednesday."
    static let width: CGFloat = 560

    static func words(_ text: String, _ count: Int) -> String {
        text.split(separator: " ").prefix(count).joined(separator: " ")
    }

    static func attributed(sentence: String, selectedWords: Int?) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 4
        let text = NSMutableAttributedString(
            string: before + sentence + after,
            attributes: [
                .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.textColor,
                .paragraphStyle: style,
            ])
        if let selectedWords {
            let range = NSRange(
                location: before.utf16.count,
                length: words(sentence, selectedWords).utf16.count)
            text.addAttribute(
                .backgroundColor, value: NSColor.selectedTextBackgroundColor, range: range)
        }
        return text
    }

    /// The TextKit 1 stack the document is drawn with and measured with.
    static func stack(
        _ text: NSAttributedString
    ) -> (NSTextStorage, NSLayoutManager, NSTextContainer) {
        let storage = NSTextStorage(attributedString: text)
        let container = NSTextContainer(
            size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        let layout = NSLayoutManager()
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        return (storage, layout, container)
    }

    static func height(of text: NSAttributedString) -> CGFloat {
        let (storage, layout, container) = stack(text)
        defer { withExtendedLifetime(storage) {} }
        return ceil(layout.usedRect(for: container).height)
    }

    /// The bounding rect of the selected sentence's line rects, relative to the text's origin.
    static func sentenceRect(of text: NSAttributedString, sentence: String) -> CGRect {
        let (storage, layout, container) = stack(text)
        defer { withExtendedLifetime(storage) {} }
        let characters = NSRange(location: before.utf16.count, length: sentence.utf16.count)
        let glyphs = layout.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
        var union = CGRect.null
        layout.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, lineGlyphs, _ in
            let part = NSIntersectionRange(lineGlyphs, glyphs)
            union = union.union(layout.boundingRect(forGlyphRange: part, in: container))
        }
        return union
    }
}

/// A read-only text view over the stack above, so what is drawn is what was measured.
struct DemoTextView: NSViewRepresentable {
    let text: NSAttributedString
    let height: CGFloat

    func makeNSView(context: Context) -> NSTextView {
        let storage = NSTextStorage(attributedString: text)
        let container = NSTextContainer(
            size: CGSize(width: DemoDocument.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        let layout = NSLayoutManager()
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        let view = NSTextView(
            frame: NSRect(x: 0, y: 0, width: DemoDocument.width, height: height),
            textContainer: container)
        view.isEditable = false
        view.isSelectable = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {}
}

/// Where everything sits in the demo, in points with the origin at the canvas's top left.
@MainActor
struct DemoGeometry {
    static let canvasWidth: CGFloat = 680
    static let window = CGPoint(x: 24, y: 24)
    static let windowWidth: CGFloat = 632
    static let titleBarHeight: CGFloat = 28
    static let textOrigin = CGPoint(x: 60, y: 24 + 28 + 24)
    static let stripHeight: CGFloat = 76
    /// A notional screen the canvas is a crop of, in AppKit coordinates, and where the canvas's
    /// top left lies on it (measured from the screen's top left).
    static let screen = CGRect(x: 0, y: 0, width: 1512, height: 945)
    static let canvasOnScreen = CGPoint(x: 320, y: 110)

    let canvas: CGSize
    let windowHeight: CGFloat
    /// The panel's frame in each frame of the storyboard, canvas coordinates.
    let panelFrames: [CGRect?]

    init(frames: [DemoFrame], models: [PanelModel?], sentence: String, settings: AppSettings) {
        let original = DemoDocument.attributed(sentence: sentence, selectedWords: nil)
        let anchorInText = DemoDocument.sentenceRect(of: original, sentence: sentence)
        let anchor = Self.toScreen(
            anchorInText.offsetBy(dx: Self.textOrigin.x, dy: Self.textOrigin.y))
        let sizes = models.map { model in
            model.map { NSHostingView(rootView: PanelView(model: $0)).fittingSize }
        }
        var layout: PanelLayout?
        var placed: [CGRect?] = []
        for size in sizes {
            guard let size else {
                placed.append(nil)
                continue
            }
            if layout == nil {
                layout = PanelLayout(
                    size: size, tallest: PanelView.tallestHeight(for: settings.modes),
                    anchor: anchor, mouse: CGPoint(x: anchor.minX, y: anchor.minY),
                    screens: [Self.screen])
            } else if let current = layout?.frame {
                _ = layout?.resize(to: size, current: current, screens: [Self.screen])
            }
            placed.append(layout.map { Self.toCanvas($0.frame) })
        }
        panelFrames = placed
        let bottom = placed.compactMap { $0?.maxY }.max() ?? 0
        windowHeight = ceil(bottom + 22 - Self.window.y)
        canvas = CGSize(
            width: Self.canvasWidth, height: Self.window.y + windowHeight + Self.stripHeight)
    }

    private static func toScreen(_ rect: CGRect) -> CGRect {
        CGRect(
            x: canvasOnScreen.x + rect.minX,
            y: screen.height - (canvasOnScreen.y + rect.maxY), width: rect.width,
            height: rect.height)
    }

    private static func toCanvas(_ frame: CGRect) -> CGRect {
        CGRect(
            x: frame.minX - canvasOnScreen.x,
            y: screen.height - canvasOnScreen.y - frame.maxY, width: frame.width,
            height: frame.height)
    }
}

/// One frame of the demo.
struct DemoCanvas: View {
    let geometry: DemoGeometry
    let frame: DemoFrame
    let model: PanelModel?
    let panelFrame: CGRect?
    let sentence: String
    let revised: String

    var body: some View {
        let text =
            frame.replaced
            ? DemoDocument.attributed(sentence: revised, selectedWords: nil)
            : DemoDocument.attributed(sentence: sentence, selectedWords: frame.selectedWords)
        ZStack(alignment: .topLeading) {
            // The desktop colour is translucent: lay it on an opaque base so the GIF flattens
            // it the way the screen shows it.
            Color(nsColor: .windowBackgroundColor)
            Color(nsColor: .underPageBackgroundColor)
            documentWindow(text: text)
                .offset(x: DemoGeometry.window.x, y: DemoGeometry.window.y)
            if let model, let panelFrame {
                PanelView(model: model)
                    .fixedSize()
                    .offset(x: panelFrame.minX, y: panelFrame.minY)
            }
            keycaps
        }
        .frame(width: geometry.canvas.width, height: geometry.canvas.height, alignment: .topLeading)
    }

    private func documentWindow(text: NSAttributedString) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return ZStack(alignment: .topLeading) {
            Color(nsColor: .textBackgroundColor)
            DemoTextView(text: text, height: DemoDocument.height(of: text))
                .frame(width: DemoDocument.width, height: DemoDocument.height(of: text))
                .offset(
                    x: DemoGeometry.textOrigin.x - DemoGeometry.window.x,
                    y: DemoGeometry.textOrigin.y - DemoGeometry.window.y)
            titleBar
        }
        .frame(
            width: DemoGeometry.windowWidth, height: geometry.windowHeight, alignment: .topLeading
        )
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color(nsColor: .separatorColor)))
    }

    private var titleBar: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            Text("Team update")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach([Color.red, .yellow, .green], id: \.self) { color in
                    Circle().fill(color.opacity(0.9)).frame(width: 12, height: 12)
                }
                Spacer()
            }
            .padding(.leading, 12)
        }
        .frame(height: DemoGeometry.titleBarHeight)
        .overlay(alignment: .bottom) { Color(nsColor: .separatorColor).frame(height: 1) }
    }

    @ViewBuilder
    private var keycaps: some View {
        let y = geometry.canvas.height - DemoGeometry.stripHeight / 2
        switch frame.keys {
        case .none:
            EmptyView()
        case .shortcut:
            HStack(spacing: 8) {
                Keycap(label: "⌃")
                Keycap(label: "⌥")
                Keycap(label: "P")
            }
            .position(x: geometry.canvas.width / 2, y: y)
        case .returnKey:
            Keycap(label: "return ↩", wide: true)
                .position(x: geometry.canvas.width / 2, y: y)
        }
    }
}

struct Keycap: View {
    let label: String
    var wide = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        Text(label)
            .font(.system(size: 20, weight: .medium, design: .rounded))
            .foregroundStyle(.primary)
            .frame(width: wide ? 96 : 44, height: 44)
            .background(shape.fill(Color(nsColor: .textBackgroundColor)))
            .overlay(shape.strokeBorder(Color(nsColor: .separatorColor)))
            .background(
                shape.fill(Color(nsColor: .separatorColor)).offset(y: 2)
            )
    }
}
