import SwiftUI
import VoltAppCore
import VoltTools

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var password = ""
    @State private var confirmation = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Master password", text: $password)
                        .keptOutOfSystemPasswords()
                    SecureField("Repeat the password", text: $confirmation)
                        .keptOutOfSystemPasswords()
                    if !password.isEmpty {
                        StrengthMeter(password: password)
                    }
                } footer: {
                    Text(
                        "It protects everything and cannot be read back. A few random words work well."
                    )
                }
                Section {
                    Button("Create vault") {
                        Task {
                            await model.createVault(password: password, confirmation: confirmation)
                        }
                    }
                    .disabled(password.isEmpty || confirmation.isEmpty || model.isBusy)
                    if model.isBusy {
                        ProgressView("Preparing your keys…")
                    }
                    FailureText()
                }
            }
            .navigationTitle("Welcome to Volt")
        }
    }
}

struct StrengthMeter: View {
    let password: String

    var body: some View {
        let strength = PasswordStrength(password)
        ProgressView(value: min(strength.bits, 100), total: 100) {
            Text(label(for: strength.level))
                .font(.caption)
        }
        .tint(color(for: strength.level))
    }

    private func label(for level: PasswordStrength.Level) -> LocalizedStringKey {
        switch level {
        case .weak: "Weak"
        case .fair: "Fair"
        case .strong: "Strong"
        }
    }

    private func color(for level: PasswordStrength.Level) -> Color {
        switch level {
        case .weak: .red
        case .fair: .orange
        case .strong: .green
        }
    }
}
