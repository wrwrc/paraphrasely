import AppKit
import ParaphraseKit
import ParaphraselyCore
import SwiftUI

/// The floating card: modes, the text, the result and what can be done with it.
///
/// A plain view: it has its own background and border, and no window code. The window layer
/// routes Return, Esc, ⌘C, ⌘R and ⌘Return itself, so none are attached here.
public struct PanelView: View {
    public static let width: CGFloat = 460
    static let padding: CGFloat = 14
    static let maxResultHeight: CGFloat = 260
    /// An upper bound on the panel's height in any state shown next to a selection: the result at
    /// `maxResultHeight` with the footer and the longest warning (456 measured, plus a margin).
    /// Placement picks the side of the selection for this height; `PanelHeightTests` keeps it
    /// an upper bound.
    static let tallestHeight: CGFloat = 480
    private static let resultInset: CGFloat = 10

    let model: PanelModel

    public init(model: PanelModel) {
        self.model = model
    }

    private var state: PanelState { model.state }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if case .notice(let notice) = state.content {
                noticeBody(notice)
            } else {
                header
                if state.isCompose { composeSection }
                resultSection
                if let failure = state.replaceFailure { replaceWarning(failure) }
                footer
            }
        }
        .padding(Self.padding)
        .frame(width: Self.width, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 2) {
            ForEach(ParaphraseMode.allCases, id: \.self) { mode in
                ModeChip(title: mode.displayName, isSelected: state.mode == mode) {
                    model.selectMode(mode)
                }
            }
            Spacer(minLength: 0)
            Button(action: model.close) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
            .accessibilityLabel("Close")
        }
    }

    // MARK: Compose

    private var composeSection: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ComposeEditor(
                text: Binding(get: { state.composeText }, set: { model.setComposeText($0) }),
                placeholder: state.mode == .translate
                    ? "Type or paste text to translate" : "Type or paste text to paraphrase")
            Button(composeVerb, action: model.paraphraseCompose)
                .buttonStyle(.prominent)
                .disabled(state.composeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help("\(composeVerb) (⌘Return)")
        }
    }

    private var composeVerb: String { state.mode == .translate ? "Translate" : "Paraphrase" }

    // MARK: Result

    @ViewBuilder private var resultSection: some View {
        switch state.phase {
        case .idle:
            EmptyView()
        case .streaming:
            VStack(alignment: .leading, spacing: 8) {
                if !state.result.isEmpty { resultBox(ResultText.plain(state.result)) }
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Writing…").font(.callout).foregroundStyle(.secondary)
                }
            }
        case .done:
            resultBox(ResultText.result(for: state))
        case .truncated:
            VStack(alignment: .leading, spacing: 8) {
                resultBox(ResultText.plain(state.result))
                cutOffMarker
            }
        case .failed(let issue):
            errorBox(issue.message)
        }
    }

    private func resultBox(_ text: NSAttributedString) -> some View {
        let width = Self.width - 2 * Self.padding - 2 * Self.resultInset
        let height = TextMeasure.height(of: text, width: width)
        return Group {
            if height > Self.maxResultHeight {
                ScrollView {
                    SelectableText(text: text).frame(height: height)
                }
                .frame(height: Self.maxResultHeight)
            } else {
                SelectableText(text: text).frame(height: height)
            }
        }
        .padding(Self.resultInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor).opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5))
    }

    private var cutOffMarker: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Cut off").font(.callout.weight(.semibold)).foregroundStyle(.orange)
                Text(state.truncationMessage ?? "")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.orange.opacity(0.12)))
    }

    private func errorBox(_ message: String) -> some View {
        let width = Self.width - 2 * Self.padding - 2 * 10 - 26
        let text = ResultText.plain(message, font: .systemFont(ofSize: 13))
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.octagon.fill")
                .font(.system(size: 16)).foregroundStyle(.red)
            SelectableText(text: text)
                .frame(height: TextMeasure.height(of: text, width: width))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.red.opacity(0.10)))
    }

    private func replaceWarning(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.orange.opacity(0.12)))
    }

    // MARK: Footer

    private var showsChangesToggle: Bool {
        state.canShowChanges && (state.phase == .streaming || !state.result.isEmpty)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if showsChangesToggle {
                Toggle(
                    "Show changes",
                    isOn: Binding(get: { state.showChanges }, set: { model.setShowChanges($0) })
                )
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(state.phase == .streaming)
            }
            Spacer(minLength: 0)
            if state.showsOpenSettings {
                Button("Open Settings", action: model.openSettings)
            }
            if state.canTryAgain {
                Button("Try again", action: model.tryAgain).help("Try again (⌘R)")
            }
            if state.canCopy {
                Button(action: model.copyResult) {
                    if state.didCopy {
                        Label("Copied", systemImage: "checkmark")
                    } else {
                        Text("Copy")
                    }
                }
                .help("Copy (⌘C)")
            }
            if state.canReplace {
                Button("Replace") { Task { await model.replace() } }
                    .buttonStyle(.prominent)
                    .help("Replace (Return)")
            }
        }
    }

    // MARK: Notice

    private func noticeBody(_ notice: PanelNotice) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 16)).foregroundStyle(.secondary)
                Text(notice.message)
                    .font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Close", action: model.close)
                    .buttonStyle(.prominent)
                    .help("Close (Esc)")
            }
        }
    }
}

private struct ModeChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .padding(.horizontal, 5)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(isSelected ? Color.accentColor : Color.primary.opacity(0.07))
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ComposeEditor: View {
    @Binding var text: String
    let placeholder: String

    var body: some View {
        TextEditor(text: $text)
            .font(.system(size: 14))
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 5)
            .padding(.vertical, 11)
            .frame(height: 90)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            )
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 14))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 10)
                        .padding(.top, 15)
                        .allowsHitTesting(false)
                }
            }
    }
}
