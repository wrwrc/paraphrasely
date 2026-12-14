import SwiftUI

/// The first-run explanation of the Accessibility permission; it updates when it is granted.
public struct OnboardingView: View {
    public static let width: CGFloat = 440

    let status: AccessibilityStatus
    let hotkey: String
    let onClose: () -> Void

    public init(status: AccessibilityStatus, hotkey: String, onClose: @escaping () -> Void) {
        self.status = status
        self.hotkey = hotkey
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 36))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text("Allow Paraphrasely to use Accessibility")
                .font(.title2.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text(
                "Paraphrasely needs it to read the text you select and to put the rewrite back "
                    + "in its place. Nothing else is read, and nothing leaves your Mac unless you "
                    + "point it at another server."
            )
            .fixedSize(horizontal: false, vertical: true)
            Text(
                "Click the button, then turn on Paraphrasely in Privacy & Security > "
                    + "Accessibility."
            )
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Button("Open Accessibility Settings", action: status.requestAccess)
                .buttonStyle(.prominent)
                .controlSize(.large)
                .padding(.top, 4)

            Divider().padding(.vertical, 2)

            HStack(spacing: 8) {
                if status.isTrusted {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text("Access granted. Select text in any app and press \(hotkey).")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Done", action: onClose).keyboardShortcut(.defaultAction)
                } else {
                    ProgressView().controlSize(.small)
                    Text("Waiting for permission…").foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(28)
        .frame(width: Self.width, alignment: .leading)
        .task { status.startObserving() }
        .onDisappear { status.stopObserving() }
    }
}
