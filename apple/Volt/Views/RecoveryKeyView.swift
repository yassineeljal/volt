import SwiftUI
import VoltAppCore

struct RecoveryKeyView: View {
    let recoveryKey: String
    @Environment(AppModel.self) private var model
    @State private var lastGroups = ""
    @State private var mismatch = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(recoveryKey)
                        .font(.title3.monospaced())
                        .textSelection(.disabled)
                        .accessibilityIdentifier("recoveryKey")
                } footer: {
                    Text(
                        """
                        Write it on paper. It is the only way back if you forget your password, \
                        and it is shown only once.
                        """)
                }
                Section("Type the last two groups") {
                    TextField("XXXX-XXXX", text: $lastGroups)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("lastGroups")
                    Button("I wrote it down") {
                        Task {
                            mismatch = await !model.confirmRecoveryKey(lastGroups: lastGroups)
                        }
                    }
                    .disabled(lastGroups.isEmpty)
                    if mismatch {
                        Text("These groups do not match.")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Recovery key")
        }
    }
}
