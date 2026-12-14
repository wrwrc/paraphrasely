import AppKit
import ParaphraselyCore

/// The floating panel: key-capable but never activating, so the source app stays in front.
/// It routes its own keys, since a non-activating panel gets no menu key equivalents.
@MainActor
final class PanelWindow: NSPanel {
    private let model: PanelModel

    init(model: PanelModel) {
        self.model = model
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: PanelView.width, height: 100),
            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        animationBehavior = .none
    }

    /// Sees every frame change that goes through `setFrame` and may replace it. The hosting view
    /// resizes its window through `setContentSize`, which ends up in `setFrame(_:display:)`.
    var frameFilter: (@MainActor (_ proposed: NSRect, _ current: NSRect) -> NSRect)?

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameFilter?(frameRect, frame) ?? frameRect, display: flag)
    }

    override func setFrame(
        _ frameRect: NSRect, display displayFlag: Bool, animate animateFlag: Bool
    ) {
        super.setFrame(
            frameFilter?(frameRect, frame) ?? frameRect, display: displayFlag, animate: animateFlag)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, handle(event) { return }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        model.close()
    }

    private func context() -> PanelKeyContext {
        let textView = firstResponder as? NSTextView
        let responder: ResponderKind
        if let textView {
            responder = textView.isEditable ? .editableText : .readOnlyText
        } else {
            responder = .none
        }
        return PanelKeyContext(
            responder: responder, hasSelection: PanelSelection.hasSelection(in: self),
            hasMarkedText: textView?.hasMarkedText() ?? false)
    }

    /// Runs the panel's action for `event`; false when the key is not the panel's.
    private func handle(_ event: NSEvent) -> Bool {
        let state = model.state
        let action = PanelKeyRouting.action(
            for: PanelKey(event: event), canReplace: state.canReplace, canCopy: state.canCopy,
            canTryAgain: state.canTryAgain, isCompose: state.isCompose, context: context())
        switch action {
        case .passThrough: return false
        case .close: model.close()
        case .replace: Task { await model.replace() }
        case .paraphrase: model.paraphraseCompose()
        case .tryAgain: model.tryAgain()
        case .copyResult: model.copyResult()
        case .edit(let command): perform(command)
        }
        return true
    }

    private func perform(_ command: EditCommand) {
        switch command {
        case .cut: _ = firstResponder?.tryToPerform(#selector(NSText.cut(_:)), with: nil)
        case .copy: _ = firstResponder?.tryToPerform(#selector(NSText.copy(_:)), with: nil)
        case .paste: _ = firstResponder?.tryToPerform(#selector(NSText.paste(_:)), with: nil)
        case .selectAll:
            _ = firstResponder?.tryToPerform(#selector(NSText.selectAll(_:)), with: nil)
        case .undo: firstResponder?.undoManager?.undo()
        case .redo: firstResponder?.undoManager?.redo()
        }
    }
}
