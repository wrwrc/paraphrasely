import AppKit
import SwiftUI

/// A read-only, mouse-selectable text view that wraps to the width it is given.
///
/// It is an `NSTextView`, so the window layer can ask whether text is selected with
/// ``PanelSelection/hasSelection(in:)``.
struct SelectableText: NSViewRepresentable {
    let text: NSAttributedString

    func makeNSView(context: Context) -> NSTextView {
        let view = NSTextView(frame: .zero)
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.isRichText = true
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.setAccessibilityRole(.staticText)
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        if view.textStorage?.isEqual(to: text) != true {
            view.textStorage?.setAttributedString(text)
        }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, nsView: NSTextView, context: Context
    ) -> CGSize? {
        let width = proposal.width ?? 400
        return CGSize(width: width, height: TextMeasure.height(of: text, width: width))
    }
}

enum TextMeasure {
    /// The height `text` needs when wrapped to `width`.
    static func height(of text: NSAttributedString, width: CGFloat) -> CGFloat {
        let storage = NSTextStorage(attributedString: text)
        let container = NSTextContainer(
            size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        let layout = NSLayoutManager()
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        return ceil(layout.usedRect(for: container).height)
    }
}

/// Lets the window layer find out whether text is selected inside the panel.
public enum PanelSelection {
    /// True when the window's first responder is a text view (the result or the compose box)
    /// with a non-empty selection. When it is, ⌘C should be left to the responder chain.
    @MainActor
    public static func hasSelection(in window: NSWindow?) -> Bool {
        guard let textView = window?.firstResponder as? NSTextView else { return false }
        return textView.selectedRange().length > 0
    }
}
