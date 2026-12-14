import Foundation
import ParaphraseKit

/// The person's modes: the seven built-ins as they ship, with the changes the person made to
/// them, and the modes the person added. A value that keeps only the changes, so an unedited
/// built-in follows the app's default text. Every operation leaves a valid, non-empty list.
public struct ModeList: Equatable, Sendable {
    /// What differs from a built-in's default. Only a changed field is stored.
    struct BuiltInChange: Codable, Equatable, Sendable {
        var deleted: Bool?
        var name: String?
        var instruction: String?
        var outputLanguage: ParaphraseMode.OutputLanguage?

        var isEmpty: Bool {
            deleted != true && name == nil && instruction == nil && outputLanguage == nil
        }
    }

    /// One of the person's own modes, as stored.
    struct CustomMode: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var instruction: String
        var outputLanguage: ParaphraseMode.OutputLanguage

        init(_ mode: ParaphraseMode) {
            id = mode.id
            name = mode.name
            instruction = mode.instruction
            outputLanguage = mode.outputLanguage
        }

        var mode: ParaphraseMode {
            ParaphraseMode(
                id: id, name: name, instruction: instruction, outputLanguage: outputLanguage)
        }
    }

    /// The stored form: the changes only.
    struct Stored: Codable, Equatable, Sendable {
        var version = 1
        var builtIns: [String: BuiltInChange] = [:]
        var custom: [CustomMode] = []
        /// The ids in the person's order; absent when the order is the default one.
        var order: [String]?

        init() {}

        init(builtIns: [String: BuiltInChange], custom: [CustomMode], order: [String]?) {
            self.builtIns = builtIns
            self.custom = custom
            self.order = order
        }

        enum CodingKeys: String, CodingKey { case version, builtIns, custom, order }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            version = try container.decode(Int.self, forKey: .version)
            builtIns = try container.decode([String: BuiltInChange].self, forKey: .builtIns)
            custom = try container.decode([CustomMode].self, forKey: .custom)
            order = try? container.decodeIfPresent([String].self, forKey: .order)
        }
    }

    /// The seven built-ins, unchanged.
    public static let defaults = ModeList()

    private var builtInChanges: [String: BuiltInChange] = [:]
    /// The person's own modes in the order they were added.
    private var custom: [ParaphraseMode] = []
    /// The ids in the person's order, a permutation of the ids in the list; nil while the order
    /// is the default one: the built-ins not deleted, then the person's own as added.
    private var order: [String]?

    public init() {}

    /// Reads stored data. Data that is missing or unreadable gives the defaults; inside readable
    /// data, an override that is invalid is ignored and an entry that is invalid, repeats an id
    /// or names no built-in is skipped. A list left empty gives the defaults.
    public init(data: Data?) {
        guard let data, let stored = try? JSONDecoder().decode(Stored.self, from: data),
            stored.version == 1
        else { return }
        var list = ModeList()
        for (id, change) in stored.builtIns {
            guard let base = ParaphraseMode.builtIn(id: id) else { continue }
            var kept = BuiltInChange()
            kept.deleted = change.deleted == true ? true : nil
            if let name = Self.trimmedIfValid(change.name, as: \.name, in: base),
                name != base.name
            {
                kept.name = name
            }
            if let text = Self.trimmedIfValid(change.instruction, as: \.instruction, in: base),
                text != base.instruction
            {
                kept.instruction = text
            }
            if let rule = change.outputLanguage, rule != base.outputLanguage {
                kept.outputLanguage = rule
            }
            if !kept.isEmpty { list.builtInChanges[id] = kept }
        }
        var seen = Set(ParaphraseMode.builtIns.map(\.id))
        for entry in stored.custom {
            var mode = entry.mode
            mode.name = mode.name.trimmingCharacters(in: .whitespacesAndNewlines)
            mode.instruction = mode.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
            guard mode.problem == nil, !mode.id.isEmpty, seen.insert(mode.id).inserted else {
                continue
            }
            list.custom.append(mode)
        }
        guard !list.modes.isEmpty else { return }
        list.order = stored.order
        list.normalizeOrder()
        self = list
    }

    /// The stored form of the list, JSON with sorted keys; nil when there is nothing to store
    /// because the list equals the defaults.
    public func encoded() -> Data? {
        guard self != .defaults else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(
            Stored(
                builtIns: builtInChanges, custom: custom.map(CustomMode.init), order: order))
    }

    /// The modes in order: the built-ins not deleted, as the person left them, then the
    /// person's own. Never empty.
    public var modes: [ParaphraseMode] {
        let inDefaultOrder = modesInDefaultOrder
        guard let order else { return inDefaultOrder }
        let byID = Dictionary(
            inDefaultOrder.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return order.compactMap { byID[$0] }
    }

    /// The built-ins not deleted, then the person's own as added.
    private var modesInDefaultOrder: [ParaphraseMode] {
        var result: [ParaphraseMode] = []
        for base in ParaphraseMode.builtIns {
            let change = builtInChanges[base.id]
            if change?.deleted == true { continue }
            result.append(
                ParaphraseMode(
                    id: base.id, name: change?.name ?? base.name,
                    instruction: change?.instruction ?? base.instruction,
                    outputLanguage: change?.outputLanguage ?? base.outputLanguage))
        }
        return result + custom
    }

    public func mode(id: String) -> ParaphraseMode? { modes.first { $0.id == id } }

    /// Whether `id` is one of the seven built-ins' ids (whether or not it was deleted).
    public func isBuiltIn(id: String) -> Bool { ParaphraseMode.builtIn(id: id) != nil }

    /// Whether `id` is a built-in in the list whose name, instruction or rule differs from its
    /// default.
    public func isModified(id: String) -> Bool {
        guard let change = builtInChanges[id], change.deleted != true else { return false }
        return change.name != nil || change.instruction != nil || change.outputLanguage != nil
    }

    /// Whether a mode may be deleted: the last one may not.
    public var canDelete: Bool { modes.count > 1 }

    /// Adds a mode at the end with a valid starter name and instruction, and the rule `keep`.
    /// A taken id is replaced by a fresh one.
    @discardableResult
    public mutating func add(id: String = UUID().uuidString) -> ParaphraseMode {
        var id = id
        while id.isEmpty || isBuiltIn(id: id) || custom.contains(where: { $0.id == id }) {
            id = UUID().uuidString
        }
        let mode = ParaphraseMode(
            id: id, name: Self.starterName, instruction: Self.starterInstruction,
            outputLanguage: .keep)
        custom.append(mode)
        normalizeOrder()
        return mode
    }

    /// Stores new text and rule for a mode, trimmed. Returns nil when stored, or the first
    /// problem, in which case nothing changed. An unknown id changes nothing and returns nil.
    @discardableResult
    public mutating func update(
        id: String, name: String, instruction: String,
        outputLanguage: ParaphraseMode.OutputLanguage
    ) -> ParaphraseMode.Problem? {
        let candidate = ParaphraseMode(
            id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            instruction: instruction.trimmingCharacters(in: .whitespacesAndNewlines),
            outputLanguage: outputLanguage)
        if let problem = candidate.problem { return problem }
        guard mode(id: id) != nil else { return nil }
        if let base = ParaphraseMode.builtIn(id: id) {
            var change = BuiltInChange()
            if candidate.name != base.name { change.name = candidate.name }
            if candidate.instruction != base.instruction {
                change.instruction = candidate.instruction
            }
            if candidate.outputLanguage != base.outputLanguage {
                change.outputLanguage = candidate.outputLanguage
            }
            builtInChanges[id] = change.isEmpty ? nil : change
        } else if let index = custom.firstIndex(where: { $0.id == id }) {
            custom[index] = candidate
        }
        normalizeOrder()
        return nil
    }

    /// Deletes a mode. False, with nothing changed, for the last mode and for an unknown id.
    @discardableResult
    public mutating func delete(id: String) -> Bool {
        guard canDelete, mode(id: id) != nil else { return false }
        if isBuiltIn(id: id) {
            builtInChanges[id] = BuiltInChange(deleted: true)
        } else {
            custom.removeAll { $0.id == id }
        }
        normalizeOrder()
        return true
    }

    /// Puts a built-in in the list back to its default text and rule; does nothing for any other
    /// mode.
    public mutating func reset(id: String) {
        guard isBuiltIn(id: id), mode(id: id) != nil else { return }
        builtInChanges[id] = nil
    }

    /// Moves the modes at `offsets` so they sit before the mode that is at `toOffset` now (the
    /// end when `toOffset` is the count), keeping their order among themselves: the meaning of
    /// SwiftUI's `onMove`. Offsets outside the list are ignored. Changes only the order.
    public mutating func move(fromOffsets offsets: IndexSet, toOffset: Int) {
        let ids = modes.map(\.id)
        let valid = offsets.filter { ids.indices.contains($0) }
        guard !valid.isEmpty else { return }
        let destination = min(max(toOffset, 0), ids.count)
        let moved = valid.map { ids[$0] }
        var rest = ids.enumerated().filter { !valid.contains($0.offset) }.map(\.element)
        rest.insert(contentsOf: moved, at: destination - valid.filter { $0 < destination }.count)
        order = rest
        normalizeOrder()
    }

    /// The seven built-ins with their default text, and none of the person's own.
    public mutating func restoreDefaults() {
        self = .defaults
    }

    /// Makes `order` a permutation of the ids in the list, or nil when it is the default order:
    /// an id that names no mode is dropped, a repeat counts once, and a mode the order lacks goes
    /// after the listed ones in the default order.
    private mutating func normalizeOrder() {
        guard let current = order else { return }
        let defaultIDs = modesInDefaultOrder.map(\.id)
        var seen = Set<String>()
        let known = Set(defaultIDs)
        var result = current.filter { known.contains($0) && seen.insert($0).inserted }
        result += defaultIDs.filter { !seen.contains($0) }
        order = result == defaultIDs ? nil : result
    }

    static let starterName = "New mode"
    static let starterInstruction = "Rewrite the text so that it is clearer and easier to read."

    private static func trimmedIfValid(
        _ value: String?, as field: WritableKeyPath<ParaphraseMode, String>, in base: ParaphraseMode
    ) -> String? {
        guard let value else { return nil }
        var probe = base
        probe[keyPath: field] = value
        guard probe.problem == nil else { return nil }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
