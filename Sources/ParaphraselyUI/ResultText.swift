import AppKit
import ParaphraseKit
import ParaphraselyCore

/// Builds the attributed text the panel shows for a result.
@MainActor enum ResultText {
    static let bodyFont = NSFont.systemFont(ofSize: 14)

    private static var paragraph: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        return style
    }

    static func plain(_ text: String, font: NSFont = bodyFont) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph,
            ])
    }

    /// The result with the changes marked: removed text struck through in red, inserted text
    /// underlined in green (so it reads without colour), unchanged text plain.
    static func diff(_ segments: [DiffSegment]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var previous: DiffSegment.Kind?
        for segment in segments {
            // A thin gap between a removal and the insertion beside it, for display only.
            if let previous, previous != .unchanged, segment.kind != .unchanged,
                previous != segment.kind
            {
                result.append(plain("\u{200A}"))
            }
            previous = segment.kind
            var attributes: [NSAttributedString.Key: Any] = [
                .font: bodyFont, .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph,
            ]
            switch segment.kind {
            case .unchanged:
                break
            case .removed:
                attributes[.foregroundColor] = NSColor.systemRed
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attributes[.backgroundColor] = NSColor.systemRed.withAlphaComponent(0.12)
            case .inserted:
                attributes[.foregroundColor] = NSColor.systemGreen
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                attributes[.backgroundColor] = NSColor.systemGreen.withAlphaComponent(0.12)
            }
            result.append(NSAttributedString(string: segment.text, attributes: attributes))
        }
        return result
    }

    /// What the result area shows for `state`.
    static func result(for state: PanelState) -> NSAttributedString {
        if let segments = state.diffSegments { return diff(segments) }
        return plain(state.result)
    }
}
