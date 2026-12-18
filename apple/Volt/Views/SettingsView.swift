import LocalAuthentication
import SwiftUI
import VoltAppCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private let hasBiometrics = LAContext().canEvaluatePolicy(
        .deviceOwnerAuthenticationWithBiometrics, error: nil)

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Picker("Lock when in the background", selection: $model.autoLockSeconds) {
                    Text("At once").tag(0)
                    Text("After 30 seconds").tag(30)
                    Text("After 1 minute").tag(60)
                    Text("After 5 minutes").tag(300)
                }
                if hasBiometrics {
                    Toggle(
                        "Unlock with biometrics",
                        isOn: Binding(
                            get: { model.isBiometricUnlockEnabled },
                            set: { enabled in
                                Task { await model.setBiometricUnlock(enabled) }
                            }))
                }
                FailureText()
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
    }
}
