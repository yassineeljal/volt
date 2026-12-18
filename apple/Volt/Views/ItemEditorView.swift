import SwiftUI
import VoltAppCore
import VoltTools
import VoltVault

struct ItemEditorView: View {
    private let id: UUID?
    @State private var draft: ItemDraft
    @State private var isGenerating = false
    @State private var isRevealed = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    init(entry: VaultSession.Entry?) {
        id = entry?.id
        _draft = State(initialValue: ItemDraft(entry?.item))
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $draft.type) {
                    Text("Login").tag(Item.Kind.login)
                    Text("Secure note").tag(Item.Kind.note)
                }
                .pickerStyle(.segmented)
                TextField("Name", text: $draft.name)
                if draft.type == .login {
                    loginFields
                }
                Section {
                    TextField("Tags, separated by commas", text: $draft.tags)
                        .textInputAutocapitalization(.never)
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(3...)
                }
                FailureText()
            }
            .navigationTitle(id == nil ? "New item" : "Edit item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!draft.isValid || model.isBusy)
                }
            }
            .sheet(isPresented: $isGenerating) {
                GeneratorView { draft.password = $0 }
            }
        }
    }

    @ViewBuilder private var loginFields: some View {
        Section {
            TextField("Username", text: $draft.username)
                .keptOutOfSystemPasswords()
            HStack {
                Group {
                    if isRevealed {
                        TextField("Password", text: $draft.password)
                            .keptOutOfSystemPasswords()
                    } else {
                        SecureField("Password", text: $draft.password)
                            .keptOutOfSystemPasswords()
                    }
                }
                Button(
                    isRevealed ? "Hide" : "Reveal",
                    systemImage: isRevealed ? "eye.slash" : "eye"
                ) { isRevealed.toggle() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
            Button("Generate a password", systemImage: "dice") { isGenerating = true }
            TextField("Websites, one per line", text: $draft.urls, axis: .vertical)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
        }
    }

    private func save() {
        Task {
            if await model.save(draft, id: id) {
                dismiss()
            }
        }
    }
}
