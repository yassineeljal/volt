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
                FieldRow(title: Text("Username"), value: username)
            }
            if let password = item.password {
                FieldRow(title: Text("Password"), value: password, isHidden: true)
            }
            if let setup = item.totp {
                OneTimeCodeRow(setup: setup)
            }
            ForEach(item.urls, id: \.self) { url in
                FieldRow(title: Text("Website"), value: url)
            }
            if let notes = item.notes {
                FieldRow(title: Text("Notes"), value: notes, isHidden: item.type == .note)
            }
            ForEach(Array(item.custom.enumerated()), id: \.offset) { _, field in
                // The name was typed by the user: it is not a key to translate.
                FieldRow(
                    title: Text(verbatim: field.key), value: field.value, isHidden: field.isHidden)
            }
            if !item.tags.isEmpty {
                LabeledContent("Tags", value: item.tags.joined(separator: ", "))
            }
            if !item.passwordHistory.isEmpty {
                Section {
                    DisclosureGroup("Password history") {
                        ForEach(Array(item.passwordHistory.enumerated()), id: \.offset) { row in
                            FieldRow(
                                title: Text("Replaced on \(date(row.element.changedAt))"),
                                value: row.element.value, isHidden: true)
                        }
                    }
                }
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

    private func date(_ seconds: Int64) -> String {
        Date(timeIntervalSince1970: TimeInterval(seconds))
            .formatted(date: .abbreviated, time: .shortened)
    }
}

/// A value with its copy button, masked until asked for when it is secret.
private struct FieldRow: View {
    let title: Text
    let value: String
    var isHidden = false

    @State private var isRevealed = false
    @State private var copyCount = 0
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                title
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
                RevealButton(isRevealed: $isRevealed)
            }
            Button("Copy", systemImage: "doc.on.doc") {
                Clipboard.copy(value, expiringIn: model.clipboardSeconds)
                copyCount += 1
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .sensoryFeedback(.success, trigger: copyCount)
    }
}
