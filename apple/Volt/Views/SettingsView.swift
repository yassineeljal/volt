import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers
import VoltAppCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var isPickingFile = false
    @State private var encryptedFile: EncryptedImport?
    @State private var summary: ImportMessage?

    private let hasBiometrics = LAContext().canEvaluatePolicy(
        .deviceOwnerAuthenticationWithBiometrics, error: nil)

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Security") {
                    Picker("Lock when in the background", selection: $model.autoLockSeconds) {
                        Text("At once").tag(0)
                        Text("After 30 seconds").tag(30)
                        Text("After 1 minute").tag(60)
                        Text("After 5 minutes").tag(300)
                    }
                    Picker("Clear the clipboard", selection: $model.clipboardSeconds) {
                        Text("After 30 seconds").tag(30)
                        Text("After 1 minute").tag(60)
                        Text("After 2 minutes").tag(120)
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
                    NavigationLink("Change master password") { ChangePasswordView() }
                }
                Section {
                    Button("Import items") { isPickingFile = true }
                        .disabled(model.isBusy)
                    NavigationLink("Export items") { ExportView() }
                    if model.isBusy {
                        ProgressView()
                    }
                    if let summary {
                        summary
                    }
                    FailureText()
                } header: {
                    Text("Your data")
                } footer: {
                    Text("Volt reads its own exports, Bitwarden JSON and Chrome CSV.")
                }
                Section {
                    NavigationLink("About") { AboutView() }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") { dismiss() }
            }
            .onAppear { model.failure = nil }
            .fileImporter(
                isPresented: $isPickingFile,
                allowedContentTypes: [.json, .commaSeparatedText, .plainText]
            ) { result in
                if case .success(let url) = result {
                    Task { await read(url) }
                }
            }
            .sheet(item: $encryptedFile) { file in
                ImportPasswordView(file: file.data) { summary = $0 }
            }
        }
    }

    private func read(_ url: URL) async {
        summary = nil
        guard let data = await model.readImportFile(at: url),
            let outcome = await model.importItems(from: data)
        else { return }
        switch outcome {
        case .imported(let result): summary = ImportMessage(result)
        case .passwordRequired: encryptedFile = EncryptedImport(data: data)
        }
    }
}

private struct EncryptedImport: Identifiable {
    let id = UUID()
    let data: Data
}
