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
    /// An upper bound on the panel's height in any state shown next to a selection, with the
    /// chips on one row: the result at `maxResultHeight` with the footer and the longest warning
    /// (456 measured, plus a margin).
    static let tallestHeightWithOneChipRow: CGFloat = 480
    /// The close button's tap area; its right 4 points reach into the panel's padding, so the
    /// glyph sits where it always has and the chips get the room.
    private static let closeWidth: CGFloat = 16
    private static let closeOverhang: CGFloat = 4
    private static let headerSpacing: CGFloat = 2
    /// The width left for the chips beside the close button.
    static let chipRowWidth: CGFloat =
        width - 2 * padding - (closeWidth - closeOverhang) - headerSpacing

    /// An upper bound on the panel's height in any state shown next to a selection, for these
    /// modes: placement picks the side of the selection for this height; `PanelHeightTests`
    /// keeps it an upper bound. Each chip row beyond the first adds its height, measured with
    /// the chip row the header shows.
    public static func tallestHeight(for modes: [ParaphraseMode]) -> CGFloat {
        let oneRow = chipRowHeight(for: Array(modes.prefix(1)))
        return tallestHeightWithOneChipRow + max(0, chipRowHeight(for: modes) - oneRow)
    }

    private static func chipRowHeight(for modes: [ParaphraseMode]) -> CGFloat {
        let row = ChipRow(modes: modes, selectedID: nil, select: { _ in })
        return NSHostingView(rootView: row).fittingSize.height
    }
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
        HStack(alignment: .top, spacing: Self.headerSpacing) {
            ChipRow(modes: model.modes, selectedID: state.mode.id) { model.selectMode($0) }
            Spacer(minLength: 0)
            Button(action: model.close) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: Self.closeWidth, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, -Self.closeOverhang)
            .help("Close (Esc)")
            .accessibilityLabel("Close")
        }
    }

    // MARK: Compose

    private var composeSection: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ComposeEditor(
                text: Binding(get: { state.composeText }, set: { model.setComposeText($0) }),
                placeholder: state.composePlaceholder)
            Button(state.composeVerb, action: model.paraphraseCompose)
                .buttonStyle(.prominent)
                .disabled(state.composeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help("\(state.composeVerb) (⌘Return)")
        }
    }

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

/// The mode chips, flowing onto as many rows as the width needs.
private struct ChipRow: View {
    let modes: [ParaphraseMode]
    let selectedID: String?
    let select: (ParaphraseMode) -> Void

    var body: some View {
        ChipFlowLayout(spacing: 2, rowSpacing: 4) {
            ForEach(modes) { mode in
                ModeChip(title: mode.name, isSelected: selectedID == mode.id) { select(mode) }
            }
        }
        .frame(width: PanelView.chipRowWidth, alignment: .leading)
    }
}

/// Lays subviews out left to right, starting a new row when the next does not fit. A subview
/// wider than a row gets the row's width.
private struct ChipFlowLayout: Layout {
    let spacing: CGFloat
    let rowSpacing: CGFloat

    private func rows(_ subviews: Subviews, width: CGFloat) -> [[(index: Int, size: CGSize)]] {
        var rows: [[(index: Int, size: CGSize)]] = [[]]
        var x: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + spacing + size.width > width {
                rows.append([])
                x = 0
            }
            x += (x > 0 ? spacing : 0) + size.width
            rows[rows.count - 1].append((index, size))
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(subviews, width: width)
        var widest: CGFloat = 0
        var height: CGFloat = 0
        for row in rows {
            widest = max(
                widest,
                row.reduce(0) { $0 + $1.size.width } + spacing * max(0, CGFloat(row.count - 1)))
            height += (row.map(\.size.height).max() ?? 0)
        }
        height += rowSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? widest, height: height)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.minX
            for (index, size) in row {
                subviews[index].place(
                    at: CGPoint(x: x, y: y), anchor: .topLeading,
                    proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += (row.map(\.size.height).max() ?? 0) + rowSpacing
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
