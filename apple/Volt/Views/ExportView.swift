import SwiftUI
import UniformTypeIdentifiers
import VoltAppCore
import VoltVault

struct ExportView: View {
    @State private var isEncrypted = true
    @State private var masterPassword = ""
    @State private var exportPassword = ""
    @State private var confirmation = ""
    @State private var isWarning = false
    @State private var isSaving = false
    /// Held only until the system has saved it.
    @State private var export: ExportResult?
    @State private var saved: ExportResult?
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                Toggle("Encrypt the file", isOn: $isEncrypted)
                if isEncrypted {
                    SecretField("Export password", text: $exportPassword)
                    SecretField("Repeat the export password", text: $confirmation)
                    if !exportPassword.isEmpty {
                        StrengthMeter(password: exportPassword)
                    }
                }
            } footer: {
                if isEncrypted {
                    Text("Without this password the file cannot be opened. It is not stored.")
                } else {
                    Text("Anyone who gets the file can read every password in it.")
                        .foregroundStyle(.red)
                }
            }
            Section {
                SecretField("Master password", text: $masterPassword)
                Button("Export") {
                    if isEncrypted { start() } else { isWarning = true }
                }
                .disabled(!isComplete || model.isBusy)
                if model.isBusy {
                    ProgressView()
                }
                FailureText()
                if let saved {
                    confirmationText(saved)
                }
            }
        }
        .navigationTitle("Export items")
        .onAppear { model.failure = nil }
        .confirmationDialog(
            "Export without encryption?", isPresented: $isWarning, titleVisibility: .visible
        ) {
            Button("Export in clear", role: .destructive, action: start)
        } message: {
            Text("Every password will be readable in the file. Delete it as soon as you are done.")
        }
        .fileExporter(
            isPresented: $isSaving, document: export.map { ExportDocument(data: $0.file) },
            contentType: .json, defaultFilename: "volt-export"
        ) { result in
            if case .success = result {
                saved = export
            }
            export = nil
        }
    }

    private var isComplete: Bool {
        !masterPassword.isEmpty
            && (!isEncrypted || (!exportPassword.isEmpty && !confirmation.isEmpty))
    }

    private func confirmationText(_ result: ExportResult) -> some View {
        VStack(alignment: .leading) {
            Text("Items exported: \(result.itemCount)")
            if result.damagedCount > 0 {
                Text("Damaged items, not in the file: \(result.damagedCount)")
                    .foregroundStyle(.red)
            }
        }
    }

    private func start() {
        saved = nil
        Task {
            export = await model.export(
                masterPassword: masterPassword,
                exportPassword: isEncrypted ? exportPassword : nil, confirmation: confirmation)
            if export != nil {
                masterPassword = ""
                exportPassword = ""
                confirmation = ""
                isSaving = true
            }
        }
    }
}

/// Lets the system write the file where the user chooses, with no temporary copy of ours.
private struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
