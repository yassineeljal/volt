import SwiftUI
import VoltAppCore
import VoltVault

struct ExportView: View {
    @State private var isEncrypted = true
    @State private var masterPassword = ""
    @State private var exportPassword = ""
    @State private var confirmation = ""
    @State private var isWarning = false
    @State private var staged: StagedExport?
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
        .sheet(item: $staged, onDismiss: model.discardStagedExport) { staged in
            DestinationPicker(file: staged.url) { isSaved in
                if isSaved {
                    saved = staged.result
                }
                self.staged = nil
            }
            .ignoresSafeArea()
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
            guard
                let result = await model.export(
                    masterPassword: masterPassword,
                    exportPassword: isEncrypted ? exportPassword : nil,
                    confirmation: confirmation),
                let url = model.stageExport(result.file)
            else { return }
            masterPassword = ""
            exportPassword = ""
            confirmation = ""
            staged = StagedExport(result: result, url: url)
        }
    }
}

private struct StagedExport: Identifiable {
    let id = UUID()
    let result: ExportResult
    let url: URL
}

/// The system panel that copies the file where the user chooses.
private struct DestinationPicker: UIViewControllerRepresentable {
    let file: URL
    let done: (_ isSaved: Bool) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(done: done)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let done: (Bool) -> Void

        init(done: @escaping (Bool) -> Void) {
            self.done = done
        }

        func documentPicker(
            _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
        ) {
            done(true)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            done(false)
        }
    }
}
