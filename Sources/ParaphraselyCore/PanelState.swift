import Foundation
import ParaphraseKit
import SelectionKit

/// A button or link a failure offers.
public enum PanelAction: Sendable, Hashable {
    case tryAgain, openSettings, copy, replace
}

/// A failure shown in the panel, in words, with what the person can do about it.
public struct PanelIssue: Sendable, Equatable {
    /// The sentence shown.
    public var message: String
    /// The actions offered next to it.
    public var actions: Set<PanelAction>

    public init(message: String, actions: Set<PanelAction>) {
        self.message = message
        self.actions = actions
    }
}

/// Why the panel shows a notice instead of a paraphrase.
public enum PanelNotice: Sendable, Equatable {
    /// The focused element is a password field.
    case secureField
    /// Secure keyboard entry is on somewhere, so the selection could not be copied.
    case secureInputActive

    /// The sentence shown.
    public var message: String {
        switch self {
        case .secureField:
            "Paraphrasely never reads password fields."
        case .secureInputActive:
            "Secure keyboard entry is on in some app (for example a terminal's Secure Keyboard "
                + "Entry), so the selection could not be copied. Turn it off there to continue."
        }
    }
}

/// What the panel is about.
public enum PanelContent: Sendable, Equatable {
    case none
    /// A selection was captured from another app.
    case capture(Capture)
    /// The person types or pastes the text themselves.
    case compose
    case notice(PanelNotice)
}

/// Where the current request stands.
public enum PanelPhase: Sendable, Equatable {
    /// Nothing sent yet.
    case idle
    case streaming
    case done
    /// The model stopped at its limit; the text that arrived is kept.
    case truncated
    case failed(PanelIssue)
}

/// Everything a view needs to draw the panel.
public struct PanelState: Sendable, Equatable {
    public var isVisible = false
    public var isCapturing = false
    public var content: PanelContent = .none
    /// The editable text in the compose state.
    public var composeText = ""
    /// The text the current request was sent with; the diff is against this.
    public var original = ""
    public var mode: ParaphraseMode = .rephrase
    public var result = ""
    public var phase: PanelPhase = .idle
    /// The reason in words after a failed Replace.
    public var replaceFailure: String?
    /// Whether Replace may be tried again after `replaceFailure`.
    public var replaceRetryable = false
    public var showChanges = false
    /// Brief "Copied" feedback; reset when the result changes.
    public var didCopy = false

    public init() {}

    /// The captured selection, when the content is one.
    public var capture: Capture? {
        if case .capture(let capture) = content { return capture }
        return nil
    }

    /// Whether the panel is in the compose state.
    public var isCompose: Bool { content == .compose }

    /// Whether the result may be put in place of the selection.
    public var canReplace: Bool {
        capture != nil && phase == .done && !result.isEmpty
            && (replaceFailure == nil || replaceRetryable)
    }

    /// Whether the result may be copied: it is not still arriving and not empty.
    public var canCopy: Bool {
        guard !result.isEmpty else { return false }
        switch phase {
        case .done, .truncated: return true
        case .idle, .streaming, .failed: return false
        }
    }

    /// Whether the same request may be sent again.
    public var canTryAgain: Bool {
        guard !original.isEmpty, capture != nil || isCompose else { return false }
        switch phase {
        case .streaming: return false
        case .failed(let issue): return issue.actions.contains(.tryAgain)
        case .idle, .done, .truncated: return true
        }
    }

    /// Whether the failure shown offers a way to the settings.
    public var showsOpenSettings: Bool {
        if case .failed(let issue) = phase { return issue.actions.contains(.openSettings) }
        return false
    }

    /// The sentence shown above a cut-off result, when the phase is `.truncated`.
    public var truncationMessage: String? {
        phase == .truncated ? Messages.truncated : nil
    }

    /// Whether the changes can be marked: the result of a pair mode (a translation) has no
    /// word-level diff to show.
    public var canShowChanges: Bool { mode.outputLanguage != .pair }

    /// The label of the compose button.
    public var composeVerb: String { mode.outputLanguage == .pair ? "Translate" : "Paraphrase" }

    /// The hint in the empty compose editor.
    public var composePlaceholder: String {
        mode.outputLanguage == .pair
            ? "Type or paste text to translate" : "Type or paste text to paraphrase"
    }

    /// The word-level changes from `original` to `result`; nil unless changes can be shown, are
    /// on, and the result is complete.
    public var diffSegments: [DiffSegment]? {
        guard canShowChanges, showChanges, phase == .done else { return nil }
        return WordDiff.diff(original: original, revised: result)
    }
}
