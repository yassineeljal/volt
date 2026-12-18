import SwiftUI
import VoltAppCore
import VoltVault

/// What an import did.
struct ImportMessage: View {
    private let summary: ImportSummary

    init(_ summary: ImportSummary) {
        self.summary = summary
    }

    var body: some View {
        VStack(alignment: .leading) {
            Text("Items imported: \(summary.added)")
            if summary.skipped > 0 {
                Text("Items of an unsupported kind, left out: \(summary.skipped)")
            }
            Text("If the file is not encrypted, delete it now.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

/// Asks the password of an encrypted export.
struct ImportPasswordView: View {
    let file: Data
    let done: (ImportMessage) -> Void

    @State private var password = ""
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecretField("Export password", text: $password)
                } footer: {
                    Text("This export is encrypted with the password chosen when it was made.")
                }
                Section {
                    Button("Import", action: submit)
                        .disabled(password.isEmpty || model.isBusy)
                    if model.isBusy {
                        ProgressView()
                    }
                    FailureText()
                }
            }
            .navigationTitle("Encrypted export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func submit() {
        Task {
            if case .imported(let summary) = await model.importItems(
                from: file, password: password)
            {
                done(ImportMessage(summary))
                dismiss()
            }
        }
    }
}
