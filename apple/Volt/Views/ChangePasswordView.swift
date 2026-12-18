import SwiftUI
import VoltAppCore

struct ChangePasswordView: View {
    @State private var current = ""
    @State private var new = ""
    @State private var confirmation = ""
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                SecretField("Current password", text: $current)
            }
            Section {
                SecretField("New password", text: $new)
                SecretField("Repeat the new password", text: $confirmation)
                if !new.isEmpty {
                    StrengthMeter(password: new)
                }
            } footer: {
                Text("Your recovery key stays the same.")
            }
            Section {
                Button("Change password", action: change)
                    .disabled(
                        current.isEmpty || new.isEmpty || confirmation.isEmpty || model.isBusy)
                if model.isBusy {
                    ProgressView("Preparing your keys…")
                }
                FailureText()
            }
        }
        .navigationTitle("Master password")
        .onAppear { model.failure = nil }
    }

    private func change() {
        Task {
            if await model.changePassword(current: current, new: new, confirmation: confirmation) {
                dismiss()
            }
        }
    }
}
