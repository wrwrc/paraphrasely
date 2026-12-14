import Foundation
import ParaphraseKit
import PropertyKit
import Testing

@testable import ParaphraselyCore

/// One thing the person does with the modes. Indexes count into the list as it is then.
enum ModeOp: Sendable {
    case add
    case edit(
        index: Int, name: String, instruction: String, outputLanguage: ParaphraseMode.OutputLanguage
    )
    case delete(index: Int)
    case reset(index: Int)
    case restore
    case setDefault(index: Int)
    /// Any indices; the body maps `from` into the list and `to` into `0...count`.
    case move(from: Int, to: Int)

    private static let letters = Gen<Character>.element(of: Array("abc xyz"))

    private static let name = Gen<String>.frequency([
        (4, .words(count: 1...3)),
        (1, .constant("")),
        (1, .constant("  \n\t ")),
        (1, .string(of: letters, length: 31...60)),
        (1, .constant("  " + String(repeating: "n", count: ParaphraseMode.maxNameLength) + "  ")),
        (1, .constant(String(repeating: "n", count: ParaphraseMode.maxNameLength + 1))),
    ])

    private static let instruction = Gen<String>.frequency([
        (4, .words(count: 1...12)),
        (1, .constant("")),
        (1, .constant(" \n ")),
        (1, .string(of: letters, length: 1001...1100)),
        (
            1,
            .constant(
                " " + String(repeating: "i", count: ParaphraseMode.maxInstructionLength) + " ")
        ),
    ])

    static let single: Gen<ModeOp> = {
        let index = Gen<Int>.int(in: 0...9)
        let rule = Gen<ParaphraseMode.OutputLanguage>.element(
            of: ParaphraseMode.OutputLanguage.allCases)
        return Gen<ModeOp>.frequency([
            (3, .constant(.add)),
            (
                6,
                zip(index, name, zip(instruction, rule)).map {
                    .edit(index: $0, name: $1, instruction: $2.0, outputLanguage: $2.1)
                }
            ),
            (4, index.map { .delete(index: $0) }),
            (2, index.map { .reset(index: $0) }),
            (1, .constant(.restore)),
            (3, index.map { .setDefault(index: $0) }),
            (
                4,
                zip(Gen<Int>.int(in: 0...30), Gen<Int>.int(in: 0...30)).map {
                    .move(from: $0, to: $1)
                }
            ),
        ])
    }()

    static let sequence = single.array(count: 1...40)
}

@MainActor
struct ModesPropertyTests {
    @Test func anySequenceOfEditsLeavesValidModesThatAreStored() throws {
        try forAll(ModeOp.sequence) { (ops: [ModeOp]) in
            let suite = "ParaphraselyCoreTests-\(UUID())"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let settings = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
            var added = 0
            for (step, op) in ops.enumerated() {
                let modes = settings.modes
                switch op {
                case .add:
                    added += 1
                    settings.addMode(id: "custom-\(added)")
                case .edit(let index, let name, let instruction, let rule):
                    let target = modes[index % modes.count]
                    let before = settings.modes
                    let problem = settings.updateMode(
                        id: target.id, name: name, instruction: instruction, outputLanguage: rule)
                    if problem != nil {
                        try ensureEqual(settings.modes, before, "a rejected edit changed the list")
                    }
                case .delete(let index):
                    let target = modes[index % modes.count]
                    let deleted = settings.deleteMode(id: target.id)
                    try ensureEqual(deleted, modes.count > 1, "delete result at step \(step)")
                case .reset(let index):
                    settings.resetMode(id: modes[index % modes.count].id)
                case .restore:
                    settings.restoreDefaultModes()
                case .setDefault(let index):
                    settings.setDefaultModeID(modes[index % modes.count].id)
                case .move(let from, let to):
                    let defaultID = settings.defaultModeID
                    settings.moveModes(
                        fromOffsets: IndexSet(integer: from % modes.count),
                        toOffset: to % (modes.count + 1))
                    try ensureEqual(
                        settings.modes.map(\.id).sorted(), modes.map(\.id).sorted(),
                        "a move changed which modes there are at step \(step)")
                    for mode in settings.modes {
                        try ensureEqual(
                            modes.first { $0.id == mode.id }, mode,
                            "a move changed a mode at step \(step)")
                    }
                    try ensureEqual(
                        settings.defaultModeID, defaultID, "a move changed the default id")
                }
                try ensure(!settings.modes.isEmpty, "no modes after step \(step): \(op)")
                for mode in settings.modes {
                    try ensure(mode.problem == nil, "invalid mode after step \(step): \(mode)")
                    try ensure(
                        mode.name == mode.name.trimmingCharacters(in: .whitespacesAndNewlines)
                            && mode.instruction
                                == mode.instruction.trimmingCharacters(
                                    in: .whitespacesAndNewlines),
                        "untrimmed mode after step \(step): \(mode)")
                }
                try ensure(
                    settings.modes.contains { $0.id == settings.defaultMode.id },
                    "default mode not in the list after step \(step)")
                try ensure(
                    settings.modes.contains { $0.id == settings.defaultModeID },
                    "default id not in the list after step \(step)")
                try ensureEqual(
                    defaults.string(forKey: "defaultMode") ?? "rephrase", settings.defaultModeID,
                    "stored default id after step \(step)")
                let fresh = AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
                try ensureEqual(fresh.modes, settings.modes, "reloaded modes after step \(step)")
                try ensureEqual(
                    fresh.defaultMode, settings.defaultMode,
                    "reloaded default mode after step \(step)")
            }
        }
    }
}
