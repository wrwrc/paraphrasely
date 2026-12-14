import ParaphraseKit
import ParaphraselyCore
import SwiftUI

/// The sheet that edits the modes: the list on top, the selected mode's fields below.
public struct ModesEditorView: View {
    public static let width: CGFloat = 480
    public static let height: CGFloat = 540

    private static let listRows: CGFloat = 6

    let model: ModesEditorModel

    @Environment(\.dismiss) private var dismiss
    @State private var confirmingRestore = false

    public init(model: ModesEditorModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            modeList
            listButtons
            Divider()
            fields
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: Self.width, height: Self.height)
        .confirmationDialog(
            model.restoreConfirmationTitle, isPresented: $confirmingRestore,
            titleVisibility: .visible
        ) {
            Button("Restore", role: .destructive) { model.restoreDefaults() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.restoreConfirmationMessage)
        }
    }

    // MARK: List

    private var modeList: some View {
        ScrollViewReader { proxy in
            List(
                selection: Binding(
                    get: { model.selectedID }, set: { if let id = $0 { model.select(id) } })
            ) {
                ForEach(model.modes) { mode in
                    HStack {
                        Text(mode.name)
                        Spacer(minLength: 8)
                        if model.isModified(mode.id) {
                            Text("Edited").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .tag(mode.id)
                }
                .onMove { model.move(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.bordered)
            .frame(height: Self.listRows * 24 + 4)
            .onChange(of: model.selectedID, initial: true) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    private var listButtons: some View {
        HStack(spacing: 0) {
            Button(action: model.add) {
                Image(systemName: "plus").frame(width: 22, height: 20)
            }
            .help("Add a mode")
            .accessibilityLabel("Add mode")
            Button(action: model.deleteSelected) {
                Image(systemName: "minus").frame(width: 22, height: 20)
            }
            .disabled(!model.canDelete)
            .help("Delete the selected mode")
            .accessibilityLabel("Delete mode")
            Button(action: model.moveSelectedUp) {
                Image(systemName: "chevron.up").frame(width: 22, height: 20)
            }
            .disabled(!model.canMoveUp)
            .help("Move Up")
            .accessibilityLabel("Move Up")
            Button(action: model.moveSelectedDown) {
                Image(systemName: "chevron.down").frame(width: 22, height: 20)
            }
            .disabled(!model.canMoveDown)
            .help("Move Down")
            .accessibilityLabel("Move Down")
            Spacer()
            Button("Restore Default Modes…") { confirmingRestore = true }
                .disabled(!model.canRestoreDefaults)
        }
    }

    // MARK: Fields

    private var fields: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Name", alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    TextField(
                        "Name", text: Binding(get: { model.name }, set: { model.setName($0) })
                    )
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    problemText(model.nameProblem)
                }
            }
            row("Output language") {
                Picker(
                    "Output language",
                    selection: Binding(
                        get: { model.outputLanguage }, set: { model.setOutputLanguage($0) })
                ) {
                    ForEach(ParaphraseMode.OutputLanguage.allCases, id: \.self) { rule in
                        Text(model.label(for: rule)).tag(rule)
                    }
                }
                .labelsHidden()
            }
            row("Instruction", alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    InstructionEditor(
                        text: Binding(
                            get: { model.instruction }, set: { model.setInstruction($0) }))
                    problemText(model.instructionProblem)
                    Text(model.instructionHint)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if model.canResetSelected {
                HStack {
                    Spacer()
                    Button("Reset to Default", action: model.resetSelected)
                }
            }
        }
    }

    @ViewBuilder private func problemText(_ problem: String?) -> some View {
        if let problem {
            Text(problem)
                .font(.callout)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row<Content: View>(
        _ title: String, alignment: VerticalAlignment = .firstTextBaseline,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: alignment, spacing: 12) {
            Text(title)
                .frame(width: 112, alignment: .trailing)
            content()
        }
    }
}

private struct InstructionEditor: View {
    @Binding var text: String

    var body: some View {
        TextEditor(text: $text)
            .font(.system(size: 13))
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 5)
            .padding(.vertical, 6)
            .frame(height: 5 * 17 + 12)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            )
    }
}
