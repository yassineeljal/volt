import SwiftUI
import VoltAppCore

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.screen {
        case .loading:
            ProgressView()
                .task { await model.start() }
        case .onboarding:
            OnboardingView()
        case .recovery(let key):
            RecoveryKeyView(recoveryKey: key)
        case .locked:
            UnlockView()
        case .unlocked:
            VaultView()
        }
    }
}

/// The last error, if any.
struct FailureText: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let failure = model.failure {
            Text(message(for: failure))
                .font(.callout)
                .foregroundStyle(.red)
        }
    }

    private func message(for failure: AppModel.Failure) -> LocalizedStringKey {
        switch failure {
        case .weakPassword: "Use at least 12 characters that are hard to guess."
        case .passwordMismatch: "The two passwords differ."
        case .wrongPassword: "Wrong password."
        case .biometricsFailed: "Biometric unlock is not available. Use your password."
        case .storage: "The vault could not be read or written."
        case .importUnrecognized:
            "This is not a Volt, Bitwarden JSON or Chrome CSV export."
        case .importDamaged: "This file is damaged. Nothing was imported."
        case .importTooLarge: "This file is too large to be imported."
        case .importTooNew: "This file was made by a newer version of Volt."
        case .importEncryptedElsewhere:
            "This export is encrypted. Export it again without encryption."
        }
    }
}
