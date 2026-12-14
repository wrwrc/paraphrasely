import Foundation
import ParaphraseKit
import Testing

@testable import ParaphraselyCore

@MainActor
struct ModeListTests {
    private func suite() -> (UserDefaults, String) {
        let name = "ParaphraselyCoreTests-\(UUID())"
        return (UserDefaults(suiteName: name)!, name)
    }

    private func settings(_ defaults: UserDefaults) -> AppSettings {
        AppSettings(defaults: defaults, preferredLanguages: ["en-US"])
    }

    private func text(_ data: Data?) -> String {
        data.flatMap { String(data: $0, encoding: .utf8) } ?? "nil"
    }

    // MARK: The list

    @Test func defaultsAreTheSevenBuiltIns() {
        #expect(ModeList.defaults.modes == ParaphraseMode.builtIns)
        #expect(ModeList.defaults.encoded() == nil)
        #expect(
            ModeList.defaults.modes.map(\.id) == [
                "rephrase", "formal", "casual", "shorter", "longer", "fix-grammar", "translate",
            ])
    }

    @Test func theLastModeCannotBeDeleted() {
        var list = ModeList()
        for mode in ParaphraseMode.builtIns.dropLast() {
            let deleted = list.delete(id: mode.id)
            #expect(deleted)
        }
        #expect(!list.canDelete)
        let last = list.delete(id: "translate")
        #expect(!last)
        #expect(list.modes == [.translate])
        let unknown = list.delete(id: "no-such-mode")
        #expect(!unknown)
    }

    @Test(arguments: ["", "   ", " \n\t "])
    func aBlankNameOrInstructionIsRejectedAndNothingChanges(blank: String) {
        var list = ModeList()
        let before = list
        var problem = list.update(
            id: "formal", name: blank, instruction: "x", outputLanguage: .keep)
        #expect(problem == .blankName)
        problem = list.update(id: "formal", name: "x", instruction: blank, outputLanguage: .keep)
        #expect(problem == .blankInstruction)
        #expect(list == before)
    }

    @Test func theCapsCountTheTrimmedText() {
        var list = ModeList()
        let before = list
        let longName = String(repeating: "n", count: ParaphraseMode.maxNameLength + 1)
        let longText = String(repeating: "i", count: ParaphraseMode.maxInstructionLength + 1)
        var problem = list.update(
            id: "formal", name: longName, instruction: "x", outputLanguage: .keep)
        #expect(problem == .nameTooLong)
        problem = list.update(id: "formal", name: "x", instruction: longText, outputLanguage: .keep)
        #expect(problem == .instructionTooLong)
        #expect(list == before)
        let name = String(repeating: "n", count: ParaphraseMode.maxNameLength)
        let instruction = String(repeating: "i", count: ParaphraseMode.maxInstructionLength)
        problem = list.update(
            id: "formal", name: " \(name) ", instruction: "\n\(instruction) ",
            outputLanguage: .free)
        #expect(problem == nil)
        #expect(list.mode(id: "formal")?.name == name)
        #expect(list.mode(id: "formal")?.instruction == instruction)
    }

    @Test func updateOfAnUnknownIdChangesNothing() {
        var list = ModeList()
        let problem = list.update(id: "nope", name: "a", instruction: "b", outputLanguage: .keep)
        #expect(problem == nil)
        #expect(list == .defaults)
    }

    @Test func addAppendsAKeepModeAtTheEndWithAValidStarter() {
        var list = ModeList()
        let first = list.add(id: "one")
        let second = list.add(id: "two")
        #expect(list.modes.suffix(2) == [first, second])
        #expect(first.outputLanguage == .keep)
        #expect(first.name == "New mode")
        #expect(first.instruction.hasPrefix("Rewrite the text so that it "))
        #expect(first.problem == nil)
        #expect(list.modes.count == 9)
        let again = list.add(id: "one")
        let clash = list.add(id: "formal")
        #expect(again.id != "one")
        #expect(clash.id != "formal")
    }

    @Test func aNameNeedNotBeUnique() {
        var list = ModeList()
        let problem = list.update(
            id: "formal", name: "Casual", instruction: "x", outputLanguage: .keep)
        #expect(problem == nil)
        #expect(list.modes.filter { $0.name == "Casual" }.count == 2)
    }

    @Test func resetPutsAModifiedBuiltInBack() {
        var list = ModeList()
        list.update(id: "formal", name: "Stiff", instruction: "Be stiff.", outputLanguage: .free)
        #expect(list.isModified(id: "formal"))
        list.reset(id: "formal")
        #expect(!list.isModified(id: "formal"))
        #expect(list == .defaults)
        let own = list.add(id: "own")
        list.reset(id: own.id)
        #expect(list.mode(id: "own") == own)
        #expect(!list.isModified(id: "own"))
    }

    @Test func aDeletedBuiltInIsNotModifiedAndResetDoesNotBringItBack() {
        var list = ModeList()
        list.delete(id: "casual")
        #expect(!list.isModified(id: "casual"))
        #expect(list.isBuiltIn(id: "casual"))
        list.reset(id: "casual")
        #expect(list.mode(id: "casual") == nil)
    }

    @Test func restoreRemovesTheOwnModesAndTheEdits() {
        var list = ModeList()
        list.add(id: "own")
        list.delete(id: "casual")
        list.update(id: "formal", name: "F", instruction: "x", outputLanguage: .free)
        list.restoreDefaults()
        #expect(list == .defaults)
        #expect(list.encoded() == nil)
    }

    // MARK: Storage

    @Test func theStoredJSONIsExact() {
        var list = ModeList()
        list.delete(id: "casual")
        list.update(
            id: "formal", name: "Formal", instruction: "Rewrite it formally.",
            outputLanguage: .keep)
        list.add(id: "6F0E")
        list.update(
            id: "6F0E", name: "Bullets", instruction: "Turn the text into a bulleted list.",
            outputLanguage: .free)
        #expect(
            text(list.encoded())
                == #"{"builtIns":{"casual":{"deleted":true},"formal":{"instruction":"#
                + #""Rewrite it formally."}},"custom":[{"id":"6F0E","instruction":"#
                + #""Turn the text into a bulleted list.","name":"Bullets","#
                + #""outputLanguage":"free"}],"version":1}"#)
        #expect(ModeList(data: list.encoded()) == list)
    }

    @Test func aFieldEqualToTheDefaultIsNotStored() {
        var list = ModeList()
        list.update(id: "formal", name: "Other", instruction: "x", outputLanguage: .free)
        let formal = ParaphraseMode.formal
        list.update(
            id: "formal", name: formal.name, instruction: formal.instruction,
            outputLanguage: .free)
        #expect(
            text(list.encoded())
                == #"{"builtIns":{"formal":{"outputLanguage":"free"}},"custom":[],"version":1}"#)
        list.update(
            id: "formal", name: formal.name, instruction: formal.instruction,
            outputLanguage: formal.outputLanguage)
        #expect(list.encoded() == nil)
    }

    @Test func anUneditedBuiltInFollowsTheDefault() {
        var list = ModeList()
        list.update(id: "formal", name: "F", instruction: "x", outputLanguage: .keep)
        let read = ModeList(data: list.encoded())
        #expect(read.mode(id: "rephrase") == ParaphraseMode.rephrase)
        #expect(read.mode(id: "formal")?.name == "F")
    }

    @Test func unreadableDataReadsAsTheDefaults() {
        let unreadable: [String] = [
            "not json", "[]", "{}", #"{"version":1,"builtIns":[],"custom":[]}"#,
            #"{"version":2,"builtIns":{"formal":{"name":"X"}},"custom":[]}"#,
            #"{"version":1,"builtIns":{"formal":{"name":3}},"custom":[]}"#,
            #"{"version":1,"builtIns":{},"custom":[{"id":"a","name":"a","instruction":"b","#
                + #""outputLanguage":"bogus"}]}"#,
        ]
        for json in unreadable {
            #expect(ModeList(data: Data(json.utf8)) == .defaults, "\(json)")
        }
        #expect(ModeList(data: Data([0xFF, 0x00, 0xFE])) == .defaults)
        #expect(ModeList(data: nil) == .defaults)
    }

    @Test func everyModeDeletedReadsAsTheDefaults() {
        let deleted = ParaphraseMode.builtIns.map { #""\#($0.id)":{"deleted":true}"# }
        let json =
            #"{"version":1,"builtIns":{"# + deleted.joined(separator: ",") + #"},"custom":[]}"#
        #expect(ModeList(data: Data(json.utf8)) == .defaults)
    }

    @Test func badEntriesAreSkippedAndBadOverridesIgnored() {
        let json = """
            {"version":1,"builtIns":{
              "formal":{"name":"  ","instruction":"Be formal.","outputLanguage":"free"},
              "casual":{"deleted":true},
              "ghost":{"deleted":true},
              "longer":{"name":"\(String(repeating: "n", count: 31))"}
            },"custom":[
              {"id":"a","name":"A","instruction":"do a","outputLanguage":"keep"},
              {"id":"b","name":" ","instruction":"do b","outputLanguage":"keep"},
              {"id":"c","name":"C","instruction":"","outputLanguage":"keep"},
              {"id":"formal","name":"F","instruction":"do f","outputLanguage":"keep"},
              {"id":"a","name":"A2","instruction":"do a2","outputLanguage":"keep"},
              {"id":"d","name":"D","instruction":"do d","outputLanguage":"pair"}
            ]}
            """
        let list = ModeList(data: Data(json.utf8))
        #expect(list.mode(id: "formal")?.name == "Formal")
        #expect(list.mode(id: "formal")?.instruction == "Be formal.")
        #expect(list.mode(id: "formal")?.outputLanguage == .free)
        #expect(list.mode(id: "casual") == nil)
        #expect(list.mode(id: "longer") == ParaphraseMode.longer)
        #expect(list.modes.suffix(2).map(\.id) == ["a", "d"])
        #expect(list.mode(id: "a")?.name == "A")
        #expect(list.modes.count == 8)
    }

    // MARK: Settings

    @Test func nothingIsStoredUntilAChange() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = settings(defaults)
        #expect(defaults.object(forKey: "modes") == nil)
        #expect(settings.modes == ParaphraseMode.builtIns)
        settings.addMode()
        #expect(defaults.data(forKey: "modes") != nil)
    }

    @Test func undoingEveryEditRemovesTheKey() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = settings(defaults)
        let formal = ParaphraseMode.formal
        settings.updateMode(id: "formal", name: "F", instruction: "x", outputLanguage: .free)
        #expect(defaults.data(forKey: "modes") != nil)
        settings.updateMode(
            id: "formal", name: formal.name, instruction: formal.instruction,
            outputLanguage: formal.outputLanguage)
        #expect(defaults.object(forKey: "modes") == nil)
        let own = settings.addMode()
        settings.deleteMode(id: own.id)
        #expect(defaults.object(forKey: "modes") == nil)
    }

    @Test func restoreDefaultModesRemovesTheKeyAndKeepsAnExistingDefault() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = settings(defaults)
        let own = settings.addMode()
        settings.deleteMode(id: "casual")
        settings.setDefaultModeID("formal")
        settings.restoreDefaultModes()
        #expect(defaults.object(forKey: "modes") == nil)
        #expect(settings.modes == ParaphraseMode.builtIns)
        #expect(settings.defaultModeID == "formal")
        settings.addMode()
        settings.setDefaultModeID(own.id)
        settings.setDefaultModeID(settings.modes.last!.id)
        settings.restoreDefaultModes()
        #expect(settings.defaultModeID == "rephrase")
        #expect(defaults.string(forKey: "defaultMode") == "rephrase")
    }

    @Test func deletingTheDefaultMakesTheFirstRemainingTheDefault() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = settings(defaults)
        settings.setDefaultModeID("casual")
        #expect(settings.deleteMode(id: "casual"))
        #expect(settings.defaultModeID == "rephrase")
        #expect(defaults.string(forKey: "defaultMode") == "rephrase")
        settings.deleteMode(id: "rephrase")
        #expect(settings.defaultMode.id == "formal")
        #expect(defaults.string(forKey: "defaultMode") == "formal")
        #expect(self.settings(defaults).defaultMode.id == "formal")
    }

    @Test func aStoredDefaultThatNoLongerExistsReadsAsTheFirstMode() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("gone", forKey: "defaultMode")
        let settings = settings(defaults)
        #expect(settings.defaultModeID == "rephrase")
        #expect(settings.defaultMode == .rephrase)
        let other = self.settings(defaults)
        other.deleteMode(id: "rephrase")
        defaults.set("rephrase", forKey: "defaultMode")
        #expect(self.settings(defaults).defaultMode.id == "formal")
    }

    @Test func aDefaultModeStoredBeforeStillReads() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("formal", forKey: "defaultMode")
        #expect(settings(defaults).defaultMode == .formal)
    }

    @Test func unknownDefaultIdsAreIgnoredWhenSet() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let h = settings(defaults)
        h.setDefaultModeID("nope")
        #expect(h.defaultModeID == "rephrase")
        #expect(defaults.object(forKey: "defaultMode") == nil)
    }

    @Test func aRejectedEditStoresNothing() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = settings(defaults)
        #expect(
            settings.updateMode(id: "formal", name: " ", instruction: "x", outputLanguage: .keep)
                == .blankName)
        #expect(defaults.object(forKey: "modes") == nil)
        #expect(settings.modes == ParaphraseMode.builtIns)
    }

    // MARK: Editor

    @Test func theEditorStartsAtTheFirstModeAndLoadsTheDraft() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let editor = ModesEditorModel(settings: settings(defaults))
        #expect(editor.selectedID == "rephrase")
        #expect(editor.name == "Rephrase")
        #expect(editor.instruction == ParaphraseMode.rephrase.instruction)
        editor.select("translate")
        #expect(editor.outputLanguage == .pair)
        editor.select("nope")
        #expect(editor.selectedID == "translate")
    }

    @Test func anInvalidDraftShowsTheMessageAndKeepsTheLastValidValue() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = settings(defaults)
        let editor = ModesEditorModel(settings: settings)
        editor.setName("Mine")
        #expect(editor.nameProblem == nil)
        editor.setName("  ")
        #expect(editor.nameProblem == "A mode needs a name.")
        #expect(editor.name == "  ")
        #expect(settings.mode("rephrase")?.name == "Mine")
        editor.setName(String(repeating: "n", count: 31))
        #expect(editor.nameProblem == "A name can be at most 30 characters.")
        editor.setName("Fine")
        #expect(editor.nameProblem == nil)
        editor.setInstruction("\n")
        #expect(editor.instructionProblem == "A mode needs an instruction.")
        #expect(settings.mode("rephrase")?.instruction == ParaphraseMode.rephrase.instruction)
        editor.setInstruction(String(repeating: "i", count: 1001))
        #expect(editor.instructionProblem == "An instruction can be at most 1,000 characters.")
        #expect(editor.instruction.count == 1001)
        #expect(settings.mode("rephrase")?.name == "Fine")
        editor.setInstruction("Fixed.")
        #expect(settings.mode("rephrase")?.instruction == "Fixed.")
        editor.setOutputLanguage(.free)
        #expect(settings.mode("rephrase")?.outputLanguage == .free)
    }

    @Test func addSelectsTheNewModeAndDeleteSelectsTheNeighbour() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let editor = ModesEditorModel(settings: settings(defaults))
        editor.add()
        #expect(editor.modes.count == 8)
        #expect(editor.selectedID == editor.modes.last?.id)
        #expect(editor.name == "New mode")
        editor.deleteSelected()
        #expect(editor.selectedID == "translate")
        editor.select("formal")
        editor.deleteSelected()
        #expect(editor.selectedID == "casual")
        #expect(editor.modes.count == 6)
    }

    @Test func theEditorCannotDeleteTheLastMode() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let editor = ModesEditorModel(settings: settings(defaults))
        while editor.canDelete { editor.deleteSelected() }
        #expect(editor.modes.count == 1)
        editor.deleteSelected()
        #expect(editor.modes.count == 1)
        #expect(!editor.canDelete)
    }

    @Test func resetAndRestoreReloadTheDraft() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let editor = ModesEditorModel(settings: settings(defaults))
        #expect(!editor.canResetSelected)
        #expect(!editor.canRestoreDefaults)
        editor.setName("Mine")
        editor.setInstruction("")
        #expect(editor.canResetSelected)
        #expect(editor.isModified("rephrase"))
        #expect(editor.isBuiltIn("rephrase"))
        editor.resetSelected()
        #expect(editor.name == "Rephrase")
        #expect(editor.nameProblem == nil && editor.instructionProblem == nil)
        #expect(!editor.canResetSelected)
        editor.add()
        let own = editor.selectedID
        #expect(!editor.isBuiltIn(own ?? ""))
        #expect(editor.canRestoreDefaults)
        editor.restoreDefaults()
        #expect(editor.selectedID == "rephrase")
        editor.select("formal")
        editor.setName("F")
        editor.restoreDefaults()
        #expect(editor.selectedID == "formal")
        #expect(editor.name == "Formal")
    }

    @Test func theHintFollowsTheRule() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let editor = ModesEditorModel(settings: settings(defaults))
        #expect(!editor.instructionHint.contains("{language}"))
        editor.setOutputLanguage(.pair)
        #expect(editor.instructionHint.contains("{language}"))
        #expect(editor.label(for: .keep) == "Same language as the text")
        #expect(
            editor.label(for: .pair)
                == "Translate between English and the translation language")
        #expect(editor.label(for: .free) == "As the instruction says")
    }

    @Test func theSummaryCountsTheModesAndTheConfirmationSaysWhatIsLost() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let editor = ModesEditorModel(settings: settings(defaults))
        #expect(editor.countSummary == "7 modes")
        editor.add()
        #expect(editor.countSummary == "8 modes")
        while editor.modes.count > 1 { editor.deleteSelected() }
        #expect(editor.countSummary == "1 mode")
        #expect(editor.restoreConfirmationTitle == "Restore the default modes?")
        #expect(editor.restoreConfirmationMessage.contains("deleted"))
    }

    @Test func eachProblemIsReportedForItsOwnField() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let editor = ModesEditorModel(settings: settings(defaults))
        editor.setName(" ")
        #expect(editor.nameProblem != nil && editor.instructionProblem == nil)
        editor.setName(String(repeating: "x", count: 31))
        #expect(editor.nameProblem != nil && editor.instructionProblem == nil)
        editor.setName("Fine")
        #expect(editor.nameProblem == nil && editor.instructionProblem == nil)
        editor.setInstruction("")
        #expect(editor.nameProblem == nil && editor.instructionProblem != nil)
        editor.setInstruction(String(repeating: "x", count: 1001))
        #expect(editor.nameProblem == nil && editor.instructionProblem != nil)
        editor.setInstruction("Do it.")
        #expect(editor.nameProblem == nil && editor.instructionProblem == nil)
    }

    @Test func reloadingTheDraftDropsARejectedEditAndItsProblem() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let editor = ModesEditorModel(settings: settings(defaults))
        editor.select("formal")
        editor.setName("")
        editor.setInstruction("")
        #expect(editor.name == "" && editor.nameProblem != nil)
        editor.reloadDraft()
        #expect(editor.selectedID == "formal")
        #expect(editor.name == "Formal")
        #expect(editor.instruction == ParaphraseMode.formal.instruction)
        #expect(editor.nameProblem == nil && editor.instructionProblem == nil)
    }

    // MARK: Order

    private func ids(_ list: ModeList) -> [String] { list.modes.map(\.id) }

    private let defaultIDs = [
        "rephrase", "formal", "casual", "shorter", "longer", "fix-grammar", "translate",
    ]

    @Test func moveUpDownFirstToLastLastToFirst() {
        var list = ModeList()
        list.move(fromOffsets: IndexSet(integer: 2), toOffset: 1)
        #expect(ids(list) == ["rephrase", "casual", "formal"] + defaultIDs.dropFirst(3))
        list = ModeList()
        list.move(fromOffsets: IndexSet(integer: 2), toOffset: 4)
        #expect(
            ids(list) == [
                "rephrase", "formal", "shorter", "casual", "longer", "fix-grammar", "translate",
            ])
        list = ModeList()
        list.move(fromOffsets: IndexSet(integer: 0), toOffset: 7)
        #expect(ids(list) == Array(defaultIDs.dropFirst()) + ["rephrase"])
        list = ModeList()
        list.move(fromOffsets: IndexSet(integer: 6), toOffset: 0)
        #expect(ids(list) == ["translate"] + defaultIDs.dropLast())
        list = ModeList()
        list.move(fromOffsets: IndexSet([0, 1]), toOffset: 4)
        #expect(
            ids(list) == [
                "casual", "shorter", "rephrase", "formal", "longer", "fix-grammar", "translate",
            ])
    }

    @Test func aMoveToTheSamePlaceStoresNothing() {
        var list = ModeList()
        list.move(fromOffsets: IndexSet(integer: 2), toOffset: 2)
        list.move(fromOffsets: IndexSet(integer: 2), toOffset: 3)
        list.move(fromOffsets: IndexSet(integer: 40), toOffset: 0)
        #expect(list == .defaults)
        #expect(list.encoded() == nil)
    }

    @Test func movingBackIntoTheDefaultOrderRemovesTheOrder() {
        var list = ModeList()
        list.move(fromOffsets: IndexSet(integer: 3), toOffset: 0)
        #expect(text(list.encoded()).contains(#""order":["#))
        list.move(fromOffsets: IndexSet(integer: 0), toOffset: 4)
        #expect(list == .defaults)
        #expect(list.encoded() == nil)
        list.update(id: "formal", name: "F", instruction: "x", outputLanguage: .keep)
        list.move(fromOffsets: IndexSet(integer: 3), toOffset: 0)
        list.move(fromOffsets: IndexSet(integer: 0), toOffset: 4)
        #expect(!text(list.encoded()).contains("order"))
        #expect(list.encoded() != nil)
    }

    @Test func storedJSONFromBeforeReadsAndWritesBackTheSame() {
        var list = ModeList()
        list.delete(id: "casual")
        list.update(
            id: "formal", name: "Formal", instruction: "Rewrite it formally.",
            outputLanguage: .keep)
        list.add(id: "6F0E")
        list.update(
            id: "6F0E", name: "Bullets", instruction: "Turn the text into a bulleted list.",
            outputLanguage: .free)
        let literal =
            #"{"builtIns":{"casual":{"deleted":true},"formal":{"instruction":"#
            + #""Rewrite it formally."}},"custom":[{"id":"6F0E","instruction":"#
            + #""Turn the text into a bulleted list.","name":"Bullets","#
            + #""outputLanguage":"free"}],"version":1}"#
        let read = ModeList(data: Data(literal.utf8))
        #expect(read == list)
        #expect(
            ids(read) == [
                "rephrase", "formal", "shorter", "longer", "fix-grammar", "translate", "6F0E",
            ])
        #expect(text(read.encoded()) == literal)
    }

    @Test func theStoredJSONWithAnOrderIsExact() {
        var list = ModeList()
        list.add(id: "own")
        list.move(fromOffsets: IndexSet(integer: 7), toOffset: 0)
        list.move(fromOffsets: IndexSet(integer: 7), toOffset: 2)
        let literal =
            #"{"builtIns":{},"custom":[{"id":"own","instruction":"#
            + #""Rewrite the text so that it is clearer and easier to read.","name":"New mode","#
            + #""outputLanguage":"keep"}],"order":["own","rephrase","translate","formal","casual","#
            + #""shorter","longer","fix-grammar"],"version":1}"#
        #expect(text(list.encoded()) == literal)
        #expect(ModeList(data: Data(literal.utf8)) == list)
    }

    @Test func theOrderIsReadForgivingly() {
        func read(_ order: String) -> [String] {
            let json =
                #"{"version":1,"builtIns":{"casual":{"deleted":true}},"custom":[],"order":"# + order
                + "}"
            return ids(ModeList(data: Data(json.utf8)))
        }
        // an id that names no mode (and a deleted built-in) is ignored
        #expect(
            read(#"["translate","ghost","casual","rephrase"]"#)
                == ["translate", "rephrase", "formal", "shorter", "longer", "fix-grammar"])
        // a repeated id counts once
        #expect(
            read(#"["formal","formal","rephrase"]"#)
                == ["formal", "rephrase", "shorter", "longer", "fix-grammar", "translate"])
        // a mode missing from the order goes after the listed ones, in the default order
        #expect(
            read(#"["translate","longer"]"#)
                == ["translate", "longer", "rephrase", "formal", "shorter", "fix-grammar"])
        // the default order, written out, is the default order
        #expect(
            read(#"["rephrase","formal","shorter","longer","fix-grammar","translate"]"#)
                == ["rephrase", "formal", "shorter", "longer", "fix-grammar", "translate"])
        #expect(
            read("[]") == ["rephrase", "formal", "shorter", "longer", "fix-grammar", "translate"])
        // an order that is not an array of strings is ignored and the rest is kept
        for bad in ["5", #""text""#, "[1,2]", #"{"a":1}"#, "null"] {
            #expect(
                read(bad) == [
                    "rephrase", "formal", "shorter", "longer", "fix-grammar", "translate",
                ], "\(bad)")
        }
    }

    @Test func aMoveChangesNoFieldAndKeepsTheDefault() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = settings(defaults)
        settings.updateMode(id: "formal", name: "F", instruction: "x", outputLanguage: .free)
        settings.setDefaultModeID("formal")
        let before = Dictionary(uniqueKeysWithValues: settings.modes.map { ($0.id, $0) })
        settings.moveModes(fromOffsets: IndexSet(integer: 1), toOffset: 7)
        #expect(settings.modes.last?.id == "formal")
        #expect(settings.defaultModeID == "formal")
        for mode in settings.modes { #expect(before[mode.id] == mode) }
        #expect(self.settings(defaults).modes == settings.modes)
    }

    @Test func restorePutsTheDefaultOrderBackAndRemovesTheKey() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = settings(defaults)
        settings.moveModes(fromOffsets: IndexSet(integer: 6), toOffset: 0)
        #expect(defaults.data(forKey: "modes") != nil)
        settings.restoreDefaultModes()
        #expect(settings.modes == ParaphraseMode.builtIns)
        #expect(defaults.object(forKey: "modes") == nil)
    }

    @Test func addDeleteAndResetAfterAReorder() {
        var list = ModeList()
        list.move(fromOffsets: IndexSet(integer: 6), toOffset: 0)
        let a = list.add(id: "a")
        #expect(ids(list) == ["translate"] + defaultIDs.dropLast() + ["a"])
        list.delete(id: "formal")
        #expect(
            ids(list) == [
                "translate", "rephrase", "casual", "shorter", "longer", "fix-grammar", "a",
            ])
        list.update(id: "casual", name: "C", instruction: "x", outputLanguage: .keep)
        list.reset(id: "casual")
        #expect(
            ids(list) == [
                "translate", "rephrase", "casual", "shorter", "longer", "fix-grammar", a.id,
            ])
        list.add(id: "b")
        list.move(fromOffsets: IndexSet(integer: 7), toOffset: 0)
        #expect(ids(list).first == "b")
        #expect(ids(list).suffix(2) == ["fix-grammar", "a"])
        #expect(ModeList(data: list.encoded()) == list)
    }

    @Test func theEditorMovesTheSelectedMode() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let editor = ModesEditorModel(settings: settings(defaults))
        #expect(!editor.canMoveUp)
        #expect(editor.canMoveDown)
        editor.moveSelectedUp()
        #expect(editor.modes.map(\.id) == defaultIDs)
        editor.moveSelectedDown()
        #expect(editor.modes.prefix(2).map(\.id) == ["formal", "rephrase"])
        #expect(editor.selectedID == "rephrase")
        #expect(editor.canMoveUp)
        editor.setName("Mine")
        editor.setInstruction("")
        editor.move(fromOffsets: IndexSet(integer: 1), toOffset: 7)
        #expect(editor.modes.last?.id == "rephrase")
        #expect(editor.selectedID == "rephrase")
        #expect(editor.name == "Mine")
        #expect(editor.instruction == "")
        #expect(editor.instructionProblem != nil)
        #expect(!editor.canMoveDown)
        #expect(editor.canMoveUp)
        editor.moveSelectedUp()
        #expect(editor.modes.suffix(2).map(\.id) == ["rephrase", "translate"])
        editor.select("formal")
        editor.moveSelectedUp()
        #expect(!editor.canMoveUp)
        #expect(editor.selectedID == "formal")
    }

    @Test func theEditorCannotMoveWithOneModeOrNoSelection() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let editor = ModesEditorModel(settings: settings(defaults))
        while editor.canDelete { editor.deleteSelected() }
        #expect(!editor.canMoveUp)
        #expect(!editor.canMoveDown)
        editor.moveSelectedDown()
        #expect(editor.modes.count == 1)
    }

    @Test func anOrderOnlyChangeCanBeRestored() {
        let (defaults, name) = suite()
        defer { defaults.removePersistentDomain(forName: name) }
        let editor = ModesEditorModel(settings: settings(defaults))
        #expect(!editor.canRestoreDefaults)
        editor.moveSelectedDown()
        #expect(editor.canRestoreDefaults)
        editor.restoreDefaults()
        #expect(editor.modes.map(\.id) == defaultIDs)
        #expect(!editor.canRestoreDefaults)
        #expect(editor.restoreConfirmationMessage.contains("in their default order"))
    }

    // MARK: The panel

    @Test func canShowChangesFollowsTheRule() {
        var state = PanelState()
        for (rule, shows) in [
            (ParaphraseMode.OutputLanguage.keep, true), (.free, true), (.pair, false),
        ] {
            state.mode = ParaphraseMode(
                id: "x", name: "x", instruction: "x", outputLanguage: rule)
            #expect(state.canShowChanges == shows)
        }
    }

    @Test func theComposeWordsFollowThePairRule() {
        var state = PanelState()
        #expect(state.composeVerb == "Paraphrase")
        #expect(state.composePlaceholder == "Type or paste text to paraphrase")
        state.mode = .translate
        #expect(state.composeVerb == "Translate")
        #expect(state.composePlaceholder == "Type or paste text to translate")
        let own = ParaphraseMode(
            id: "t", name: "T", instruction: "{language}", outputLanguage: .pair)
        #expect(
            Messages.issue(for: ParaphraseError.emptyInput, mode: own).message
                == "There is no text to translate.")
    }

    @Test func anEditWhileARequestIsInFlightAppliesToTheNextRequest() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        let old = ParaphraseMode.rephrase.instruction
        #expect(h.engine.streams[0].mode.instruction == old)
        h.settings.updateMode(
            id: "rephrase", name: "Rephrase", instruction: "New words.", outputLanguage: .keep)
        h.engine.streams[0].yield("a")
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
        #expect(h.engine.streams[0].mode.instruction == old)
        h.model.tryAgain()
        #expect(h.engine.streams[1].mode.instruction == "New words.")
        h.model.selectMode(.formal)
        h.settings.updateMode(
            id: "formal", name: "Formal", instruction: "Formally.", outputLanguage: .keep)
        h.model.selectMode(.formal)
        #expect(h.engine.streams[3].mode.instruction == "Formally.")
        #expect(h.model.modes == h.settings.modes)
    }

    @Test func aDeletedModeStillRunsForTryAgain() async {
        let h = Harness()
        defer { h.cleanup() }
        await h.press()
        h.engine.streams[0].finish()
        await h.model.waitUntilIdle()
        h.settings.deleteMode(id: "rephrase")
        h.model.tryAgain()
        #expect(h.engine.streams[1].mode == .rephrase)
    }
}

extension AppSettings {
    fileprivate func mode(_ id: String) -> ParaphraseMode? { modeList.mode(id: id) }
}
