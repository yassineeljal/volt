import SwiftUI
import VoltAppCore
import VoltTools

/// The current one-time code of an item, with the time left. The setup key is never shown.
struct OneTimeCodeRow: View {
    let setup: String

    @Environment(AppModel.self) private var model
    @State private var copyCount = 0

    var body: some View {
        if let totp = TOTP(setup) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                row(totp, at: context.date)
            }
            .sensoryFeedback(.success, trigger: copyCount)
        } else {
            LabeledContent("One-time code") {
                Text("This setup key cannot be read.")
            }
        }
    }

    private func row(_ totp: TOTP, at date: Date) -> some View {
        let code = totp.code(at: date)
        let remaining = totp.secondsRemaining(at: date)
        return HStack {
            VStack(alignment: .leading) {
                Text("One-time code")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: grouped(code))
                    .font(.title3.monospaced())
                    .accessibilityLabel(Text(verbatim: code).speechSpellsOutCharacters())
                    .accessibilityIdentifier("oneTimeCode")
            }
            Spacer()
            // Read on demand by VoiceOver, not announced at every tick.
            Text(verbatim: "\(remaining)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel("Seconds left: \(remaining)")
            Button("Copy code", systemImage: "doc.on.doc") {
                Clipboard.copy(totp.code(at: Date()), expiringIn: model.clipboardSeconds)
                copyCount += 1
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
    }

    /// Split in two halves, easier to read and type.
    private func grouped(_ code: String) -> String {
        let half = code.count / 2
        return "\(code.prefix(half)) \(code.dropFirst(half))"
    }
}
