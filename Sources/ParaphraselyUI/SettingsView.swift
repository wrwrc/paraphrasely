import ParaphraseKit
import ParaphraselyCore
import SelectionKit
import SwiftUI

/// The settings form: model source, shortcut, paraphrasing defaults and the Accessibility permission.
public struct SettingsView: View {
    public static let width: CGFloat = 480

    let model: SettingsModel
    let accessibility: AccessibilityStatus

    @State private var address: String
    @FocusState private var addressFocused: Bool
    @State private var editingModes = false

    public init(model: SettingsModel, accessibility: AccessibilityStatus) {
        self.model = model
        self.accessibility = accessibility
        _address = State(initialValue: model.settings.serverAddress)
    }

    public var body: some View {
        Form {
            modelSection
            shortcutSection
            paraphrasingSection
            accessibilitySection
        }
        .formStyle(.grouped)
        .frame(width: Self.width)
        .sheet(isPresented: $editingModes) {
            ModesEditorView(model: model.modesEditor)
                .onAppear { model.modesEditor.reloadDraft() }
        }
    }

    // MARK: Model

    private var modelSection: some View {
        Section("Model") {
            sourcePicker
            switch model.settings.modelSource {
            case .server: serverRows
            case .apple: statusRow
            }
        }
    }

    private var sourcePicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker(
                "Model source",
                selection: Binding(
                    get: { model.settings.modelSource }, set: { model.setModelSource($0) })
            ) {
                ForEach(ModelSource.allCases, id: \.self) { source in
                    Text(source.displayName).tag(source)
                        .selectionDisabled(source == .apple && !model.canChooseOnDevice)
                }
            }
            if let note = model.onDeviceChoiceNote {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var serverRows: some View {
        LabeledContent("Address") {
            VStack(alignment: .trailing, spacing: 4) {
                TextField("Address", text: $address)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .focused($addressFocused)
                    .onSubmit(applyAddress)
                    .onChange(of: addressFocused) { _, focused in
                        if !focused { applyAddress() }
                    }
                if let error = model.addressError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
        }
        Picker("Model", selection: modelSelection) {
            Text("Automatic").tag(String?.none)
            if let stored = model.settings.modelName,
                !model.models.contains(where: { $0.id == stored })
            {
                Text("\(stored) (not offered)").tag(Optional(stored))
            }
            ForEach(model.models) { offered in
                Text(offered.id).tag(Optional(offered.id))
            }
        }
        statusRow
        if !model.isLoopback {
            Label {
                Text("Text you paraphrase will be sent to \(host), off this Mac.")
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .font(.callout)
        }
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            connectionIndicator
            VStack(alignment: .leading, spacing: 2) {
                Text(model.connectionSummary)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = model.connectionDetail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Button("Check") { Task { await model.checkConnection() } }
                .disabled(model.isChecking)
        }
    }

    private var modelSelection: Binding<String?> {
        Binding(get: { model.settings.modelName }, set: { model.setModelName($0) })
    }

    private var host: String {
        AppSettings.parseServerAddress(model.settings.serverAddress)?.host
            ?? model.settings.serverAddress
    }

    private func applyAddress() {
        if model.applyServerAddress(address) {
            address = model.settings.serverAddress
        }
    }

    @ViewBuilder private var connectionIndicator: some View {
        if model.isChecking {
            ProgressView().controlSize(.small)
        } else {
            Circle().fill(connectionColor).frame(width: 8, height: 8)
        }
    }

    private var connectionColor: Color {
        switch model.settings.modelSource {
        case .server:
            switch model.connection {
            case nil: Color.gray
            case .ready: Color.green
            case .unreachable, .modelNotOffered, .noChatModel: Color.red
            }
        case .apple:
            switch model.onDeviceAvailability {
            case nil: Color.gray
            case .available: Color.green
            case .unavailable: Color.red
            }
        }
    }

    // MARK: Shortcut

    private var shortcutSection: some View {
        Section("Shortcut") {
            VStack(alignment: .trailing, spacing: 4) {
                HStack {
                    Text("Paraphrase selection")
                    Spacer(minLength: 8)
                    ShortcutRecorder(model: model).frame(width: 150, height: 24)
                }
                if let error = model.hotkeyError {
                    Text(error)
                        .font(.caption).foregroundStyle(.red)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
    }

    // MARK: Paraphrasing

    private var paraphrasingSection: some View {
        Section("Paraphrasing") {
            Picker(
                "Default mode",
                selection: Binding(
                    get: { model.settings.defaultModeID }, set: { model.setDefaultMode($0) })
            ) {
                ForEach(model.settings.modes) { mode in
                    Text(mode.name).tag(mode.id)
                }
            }
            LabeledContent("Modes") {
                HStack(spacing: 8) {
                    Text(model.modesEditor.countSummary).foregroundStyle(.secondary)
                    Button("Edit Modes…") { editingModes = true }
                }
            }
            Picker(
                "Translation language",
                selection: Binding(
                    get: { model.settings.translationLanguage },
                    set: { model.setTranslationLanguage($0) })
            ) {
                ForEach(TranslationLanguage.allCases, id: \.self) { language in
                    Text(language.englishName).tag(language)
                }
            }
            Text(
                "Text in this language is translated into English; "
                    + "anything else into this language."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if let note = model.translationNote {
                Text(note)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Toggle(
                "Start with Show changes on",
                isOn: Binding(
                    get: { model.settings.showChangesByDefault },
                    set: { model.setShowChangesByDefault($0) }))
        }
    }

    // MARK: Accessibility

    private var accessibilitySection: some View {
        Section("Accessibility") {
            LabeledContent("Permission") {
                if accessibility.isTrusted {
                    Label("Granted", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Label("Not granted", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            Text(
                "Paraphrasely needs it to read the text you select and to put the rewrite back "
                    + "in its place. Nothing else is read."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Button("Open Accessibility Settings", action: accessibility.openSettings)
        }
    }
}
