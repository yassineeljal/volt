import SwiftUI
import VoltAppCore
import VoltVault

struct ItemDetailView: View {
    let entry: VaultSession.Entry
    @Environment(AppModel.self) private var model
    @State private var isEditing = false
    @State private var isConfirmingDeletion = false

    var body: some View {
        let item = entry.item
        Form {
            if let username = item.username {
                FieldRow(title: "Username", value: username)
            }
            if let password = item.password {
                FieldRow(title: "Password", value: password, isHidden: true)
            }
            ForEach(item.urls, id: \.self) { url in
                FieldRow(title: "Website", value: url)
            }
            if let notes = item.notes {
                FieldRow(title: "Notes", value: notes, isHidden: item.type == .note)
            }
            ForEach(Array(item.custom.enumerated()), id: \.offset) { _, field in
                FieldRow(title: "\(field.key)", value: field.value, isHidden: field.isHidden)
            }
            if !item.tags.isEmpty {
                LabeledContent("Tags", value: item.tags.joined(separator: ", "))
            }
            Section {
                Button("Delete item", role: .destructive) { isConfirmingDeletion = true }
            }
        }
        .navigationTitle(item.name)
        .toolbar {
            Button("Edit") { isEditing = true }
        }
        .sheet(isPresented: $isEditing) {
            ItemEditorView(entry: entry)
        }
        .confirmationDialog("Delete this item?", isPresented: $isConfirmingDeletion) {
            Button("Delete", role: .destructive) {
                Task { await model.delete(id: entry.id) }
            }
        }
    }
}

/// A value with its copy button, masked until asked for when it is secret.
private struct FieldRow: View {
    let title: LocalizedStringKey
    let value: String
    var isHidden = false

    @State private var isRevealed = false
    @State private var copyCount = 0

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if isHidden && !isRevealed {
                    Text(verbatim: "••••••••")
                        .accessibilityLabel("Hidden")
                } else {
                    Text(value)
                        .font(isHidden ? .body.monospaced() : .body)
                }
            }
            Spacer()
            if isHidden {
                Button(
                    isRevealed ? "Hide" : "Reveal",
                    systemImage: isRevealed ? "eye.slash" : "eye"
                ) { isRevealed.toggle() }
            }
            Button("Copy", systemImage: "doc.on.doc") {
                Clipboard.copy(value)
                copyCount += 1
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .sensoryFeedback(.success, trigger: copyCount)
    }
}
