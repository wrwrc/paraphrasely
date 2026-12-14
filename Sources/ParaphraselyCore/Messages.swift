import Foundation
import ParaphraseKit
import SelectionKit

/// The sentences the app shows for failures, in one place.
enum Messages {
    static let truncated =
        "The model stopped before finishing, so this text is cut off. "
        + "Try again, or copy what there is."

    /// The issue shown for a failed request. Cancellation is the caller's to ignore.
    static func issue(for error: Error, mode: ParaphraseMode = .rephrase) -> PanelIssue {
        guard let error = error as? ParaphraseError else {
            return PanelIssue(
                message: "The request failed: \(error.localizedDescription)",
                actions: [.tryAgain])
        }
        switch error {
        case .serverUnreachable(let url):
            return PanelIssue(
                message: "Can't reach the model server at \(url.absoluteString). "
                    + "Check that it is running, or change the address in Settings.",
                actions: [.tryAgain, .openSettings])
        case .modelNotOffered(let requested, let offered):
            let list =
                offered.isEmpty
                ? "It offers no chat model." : "It offers: \(offered.joined(separator: ", "))."
            return PanelIssue(
                message: "The server doesn't offer the model \"\(requested)\". \(list) "
                    + "Choose another in Settings.",
                actions: [.tryAgain, .openSettings])
        case .noChatModel(let offered):
            let list = offered.isEmpty ? "" : " It lists: \(offered.joined(separator: ", "))."
            return PanelIssue(
                message: "The server offers no chat model to work with.\(list) "
                    + "Load one on the server, or change the address in Settings.",
                actions: [.tryAgain, .openSettings])
        case .requestFailed(let status, let message):
            let text =
                status.map { "The server refused the request (HTTP \($0)): \(message)" }
                ?? "The request failed: \(message)"
            return PanelIssue(message: text, actions: [.tryAgain])
        case .inputTooLong(let estimated, let limit):
            return PanelIssue(
                message: "The text is too long for the model: about \(estimated) tokens, "
                    + "and it accepts about \(limit). Select a shorter passage.",
                actions: [])
        case .emptyInput:
            let verb = mode.outputLanguage == .pair ? "translate" : "paraphrase"
            return PanelIssue(message: "There is no text to \(verb).", actions: [])
        case .outputTruncated:
            return PanelIssue(message: truncated, actions: [.tryAgain, .copy])
        case .onDeviceUnavailable(let reason):
            return PanelIssue(
                message: onDeviceUnavailable(reason),
                actions: reason == .modelNotReady ? [.tryAgain, .openSettings] : [.openSettings])
        case .guardrailViolation:
            return PanelIssue(
                message: "Apple's safety guardrails stopped this request, so there is no rewrite.",
                actions: [.tryAgain])
        case .refusal:
            return PanelIssue(
                message: "Apple's model refused to rewrite this text.", actions: [.tryAgain])
        case .unsupportedLanguage(let code):
            let name = Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
            return PanelIssue(
                message: "Apple's model doesn't support \(name), so it can't do this request.",
                actions: [.openSettings])
        case .cancelled:
            return PanelIssue(message: error.localizedDescription, actions: [.tryAgain])
        }
    }

    /// Why a Replace failed, and whether trying it again could help.
    static func replaceFailure(
        _ error: ReplaceError, appName: String?
    ) -> (message: String, retryable: Bool) {
        let app = appName ?? "The app"
        switch error {
        case .notTrusted:
            return (
                "Paraphrasely no longer has Accessibility permission, so it can't put the text "
                    + "back. Grant it again in System Settings, or copy the text instead.",
                false
            )
        case .sourceAppGone:
            return ("\(app) has quit, so the text can't be put back. Copy it instead.", false)
        case .sourceAppNotFrontmost:
            return (
                "\(app) could not be brought to the front, so the text wasn't put back. "
                    + "Try again, or copy it instead.",
                true
            )
        case .secureField:
            return ("That is a password field, so Paraphrasely won't write into it.", false)
        case .secureInputActive:
            return (
                "Secure keyboard entry is on, so the paste was refused. Turn it off, or copy "
                    + "the text instead.",
                false
            )
        case .pasteFailed:
            return (
                "The text could not be pasted into \(appName ?? "the app"). "
                    + "Try again, or copy it instead.", true
            )
        }
    }

    /// One line for the menu and the settings window.
    static func connectionSummary(_ status: ConnectionStatus?) -> String {
        switch status {
        case nil:
            "Not checked yet"
        case .ready(let model):
            "Connected: \(model.id)"
        case .unreachable(let url, _):
            "Can't reach the server at \(url.absoluteString)"
        case .modelNotOffered(let requested, _):
            "The server doesn't offer \(requested)"
        case .noChatModel:
            "The server offers no chat model"
        }
    }

    /// Why Apple's on-device model cannot be used, and where the person can change that.
    static func onDeviceUnavailable(_ reason: OnDeviceUnavailableReason) -> String {
        switch reason {
        case .systemTooOld:
            "Apple Intelligence needs macOS 27 or later."
        case .deviceNotEligible:
            "This Mac can't run Apple Intelligence."
        case .appleIntelligenceNotEnabled:
            "Apple Intelligence is turned off. "
                + "Turn it on in System Settings > Apple Intelligence & Siri."
        case .modelNotReady:
            "Apple Intelligence is still getting its model ready (it may be downloading). "
                + "Try again later."
        }
    }

    /// One line for the settings window and the menu while Apple's model is the source.
    static func onDeviceSummary(_ availability: OnDeviceAvailability?) -> String {
        switch availability {
        case nil: "Not checked yet"
        case .available: "Using Apple Intelligence (on this Mac)"
        case .unavailable(let reason): onDeviceUnavailable(reason)
        }
    }

    /// The note under the translation language when Apple's model does not list it.
    static func translationNotListedOnDevice(_ language: TranslationLanguage) -> String {
        "Apple's model doesn't list \(language.englishName). "
            + "Translation may still work; check the result."
    }

    /// Why a shortcut could not be set.
    static func hotkeyFailure(_ error: HotkeyError, hotkey: Hotkey) -> String {
        switch error {
        case .invalid:
            "Use at least one of ⌃, ⌥ or ⌘, or a function key."
        case .alreadyTaken:
            "\(hotkey.displayString) is already used by another app or by macOS. Choose another."
        case .registrationFailed(let status):
            "macOS refused the shortcut (error \(status))."
        }
    }

    /// The line the status menu shows while the stored shortcut is not registered.
    static func hotkeyMenuNotice(_ error: HotkeyError, hotkey: Hotkey) -> String {
        let name = hotkey.displayString
        switch error {
        case .invalid:
            return "\(name) can't be used as a shortcut. Choose another in Settings."
        case .alreadyTaken:
            return "\(name) is used by another app. Choose another in Settings."
        case .registrationFailed(let status):
            return "macOS refused \(name) (error \(status)). Choose another in Settings."
        }
    }

    /// Why a check found the server unreachable, as the server or the system put it.
    static func connectionDetail(_ status: ConnectionStatus?) -> String? {
        guard case .unreachable(_, let reason) = status, !reason.isEmpty else { return nil }
        return reason
    }

    // MARK: Modes

    /// What is wrong with a mode being edited, in words.
    static func modeProblem(_ problem: ParaphraseMode.Problem) -> String {
        switch problem {
        case .blankName:
            "A mode needs a name."
        case .nameTooLong:
            "A name can be at most \(count(ParaphraseMode.maxNameLength)) characters."
        case .blankInstruction:
            "A mode needs an instruction."
        case .instructionTooLong:
            "An instruction can be at most "
                + "\(count(ParaphraseMode.maxInstructionLength)) characters."
        }
    }

    /// The name of an output-language rule, for the picker.
    static func outputLanguageLabel(_ rule: ParaphraseMode.OutputLanguage) -> String {
        switch rule {
        case .keep: "Same language as the text"
        case .pair: "Translate between English and the translation language"
        case .free: "As the instruction says"
        }
    }

    /// How many modes there are, for the settings row.
    static func modeCount(_ number: Int) -> String {
        number == 1 ? "1 mode" : "\(number) modes"
    }

    static let restoreDefaultModesTitle = "Restore the default modes?"
    static let restoreDefaultModesMessage =
        "The seven built-in modes come back with their default text, in their default order, "
        + "and the modes you added are deleted."

    /// A line under the instruction that says what it should contain, for the mode's rule.
    static func instructionHint(_ rule: ParaphraseMode.OutputLanguage) -> String {
        switch rule {
        case .keep:
            "Say what to do with the text. The result stays in the language of the text."
        case .pair:
            "Write \(ParaphraseMode.languageToken) where the language goes: text in the "
                + "translation language is translated into English, and other text into it."
        case .free:
            "Say what to do with the text, and which language the result is in if it matters."
        }
    }

    private static func count(_ number: Int) -> String {
        number.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    static let addressHint = "Enter an address like http://127.0.0.1:8000."
}
