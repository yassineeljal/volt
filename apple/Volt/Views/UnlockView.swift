import SwiftUI
import VoltAppCore

struct UnlockView: View {
    @Environment(AppModel.self) private var model
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Master password", text: $password)
                        .keptOutOfSystemPasswords()
                        .onSubmit(unlock)
                    Button("Unlock", action: unlock)
                        .disabled(password.isEmpty || model.isBusy)
                    if model.isBusy {
                        ProgressView()
                    }
                    FailureText()
                }
                if model.canUseBiometrics {
                    Section {
                        Button("Unlock with biometrics", systemImage: "faceid", action: biometrics)
                    }
                }
            }
            .navigationTitle("Volt is locked")
        }
    }

    private func unlock() {
        let typed = password
        password = ""
        Task { await model.unlock(password: typed) }
    }

    private func biometrics() {
        let reason = String(localized: "Unlock your vault")
        Task { await model.unlockWithBiometrics(reason: reason) }
    }
}
