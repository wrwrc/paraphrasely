import Foundation
import Observation
import ParaphraseKit

/// What the settings window's modes section shows and does: the list, the selected mode and a
/// draft of it. Each change to the draft is applied at once; when it is not valid the message
/// says why, the draft keeps what was typed and the stored mode stays as it was.
@MainActor @Observable
public final class ModesEditorModel {
    /// The id of the mode being edited.
    public private(set) var selectedID: String?
    /// The draft name of the selected mode, as typed.
    public private(set) var name = ""
    /// The draft instruction of the selected mode, as typed.
    public private(set) var instruction = ""
    public private(set) var outputLanguage: ParaphraseMode.OutputLanguage = .keep
    /// Why the draft's name is not stored, in words; nil when it is fine.
    public private(set) var nameProblem: String?
    /// Why the draft's instruction is not stored, in words; nil when it is fine.
    public private(set) var instructionProblem: String?

    @ObservationIgnored private let settings: AppSettings

    public init(settings: AppSettings) {
        self.settings = settings
        select(settings.modes[0].id)
    }

    /// The modes, in order.
    public var modes: [ParaphraseMode] { settings.modes }

    /// Selects a mode and loads it as the draft. An unknown id is ignored.
    public func select(_ id: String) {
        guard let mode = settings.modeList.mode(id: id) else { return }
        selectedID = id
        load(mode)
    }

    public func setName(_ text: String) {
        name = text
        apply()
    }

    public func setInstruction(_ text: String) {
        instruction = text
        apply()
    }

    public func setOutputLanguage(_ rule: ParaphraseMode.OutputLanguage) {
        outputLanguage = rule
        apply()
    }

    /// Adds a mode at the end and selects it.
    public func add() {
        select(settings.addMode().id)
    }

    /// Whether the selected mode may be deleted: the last one may not.
    public var canDelete: Bool { selectedID != nil && settings.modeList.canDelete }

    /// Deletes the selected mode and selects the one that took its place, or the last.
    public func deleteSelected() {
        guard let id = selectedID, let index = modes.firstIndex(where: { $0.id == id }),
            settings.deleteMode(id: id)
        else { return }
        let remaining = modes
        select(remaining[min(index, remaining.count - 1)].id)
    }

    /// Moves modes as a drag in the list does (SwiftUI's `onMove`). The selection stays with its
    /// mode and the draft is untouched.
    public func move(fromOffsets offsets: IndexSet, toOffset: Int) {
        settings.moveModes(fromOffsets: offsets, toOffset: toOffset)
    }

    /// Whether the selected mode has one above it.
    public var canMoveUp: Bool { selectedIndex.map { $0 > 0 } ?? false }

    /// Whether the selected mode has one below it.
    public var canMoveDown: Bool { selectedIndex.map { $0 < modes.count - 1 } ?? false }

    public func moveSelectedUp() {
        guard canMoveUp, let index = selectedIndex else { return }
        move(fromOffsets: IndexSet(integer: index), toOffset: index - 1)
    }

    public func moveSelectedDown() {
        guard canMoveDown, let index = selectedIndex else { return }
        move(fromOffsets: IndexSet(integer: index), toOffset: index + 2)
    }

    private var selectedIndex: Int? {
        selectedID.flatMap { id in modes.firstIndex { $0.id == id } }
    }

    /// Whether the selected mode is a built-in whose name, instruction or rule was changed.
    public var canResetSelected: Bool { selectedID.map(isModified) ?? false }

    /// Puts the selected built-in back to its default and reloads the draft.
    public func resetSelected() {
        guard let id = selectedID, canResetSelected else { return }
        settings.resetMode(id: id)
        reloadSelected()
    }

    /// Whether the list differs from the defaults.
    public var canRestoreDefaults: Bool { settings.modeList != .defaults }

    /// Puts back the built-ins and removes the person's own modes. The selection stays when it
    /// still exists, else the first mode is selected.
    public func restoreDefaults() {
        settings.restoreDefaultModes()
        if let id = selectedID, settings.modeList.mode(id: id) != nil {
            reloadSelected()
        } else {
            select(settings.modes[0].id)
        }
    }

    public func isBuiltIn(_ id: String) -> Bool { settings.modeList.isBuiltIn(id: id) }

    public func isModified(_ id: String) -> Bool { settings.modeList.isModified(id: id) }

    /// A line about what the selected draft's instruction should say, for its rule.
    public var instructionHint: String { Messages.instructionHint(outputLanguage) }

    /// "7 modes", for the settings row.
    public var countSummary: String { Messages.modeCount(modes.count) }

    /// The confirmation shown before `restoreDefaults`.
    public var restoreConfirmationTitle: String { Messages.restoreDefaultModesTitle }
    public var restoreConfirmationMessage: String { Messages.restoreDefaultModesMessage }

    /// The name of a rule, for the picker.
    public func label(for rule: ParaphraseMode.OutputLanguage) -> String {
        Messages.outputLanguageLabel(rule)
    }

    private func apply() {
        guard let id = selectedID else { return }
        let problem = settings.updateMode(
            id: id, name: name, instruction: instruction, outputLanguage: outputLanguage)
        let message = problem.map(Messages.modeProblem)
        switch problem {
        case .blankName, .nameTooLong:
            nameProblem = message
            instructionProblem = nil
        case .blankInstruction, .instructionTooLong:
            nameProblem = nil
            instructionProblem = message
        case nil:
            nameProblem = nil
            instructionProblem = nil
        }
    }

    /// Called when the sheet appears: the draft goes back to what is stored for the selection
    /// and the problems are cleared. The selection stays when it still exists, else the first
    /// mode is selected.
    public func reloadDraft() {
        if let id = selectedID, settings.modeList.mode(id: id) != nil {
            reloadSelected()
        } else {
            select(settings.modes[0].id)
        }
    }

    private func reloadSelected() {
        guard let id = selectedID, let mode = settings.modeList.mode(id: id) else { return }
        load(mode)
    }

    private func load(_ mode: ParaphraseMode) {
        name = mode.name
        instruction = mode.instruction
        outputLanguage = mode.outputLanguage
        nameProblem = nil
        instructionProblem = nil
    }
}
