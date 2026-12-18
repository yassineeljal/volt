import SwiftUI
import VoltAppCore
import VoltVault

struct VaultView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: UUID?
    @State private var isAdding = false
    @State private var isShowingSettings = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $selection) {
                if model.damagedCount > 0 {
                    Label(
                        "Damaged items: \(model.damagedCount)",
                        systemImage: "exclamationmark.triangle"
                    )
                    .foregroundStyle(.red)
                }
                ForEach(model.visibleEntries, id: \.id) { entry in
                    EntryRow(entry: entry)
                }
            }
            .overlay {
                if model.entries.isEmpty {
                    ContentUnavailableView(
                        "No items yet", systemImage: "key",
                        description: Text("Add a login or a secure note."))
                }
            }
            .searchable(text: $model.query)
            .navigationTitle("Volt")
            .toolbar { toolbar }
        } detail: {
            if let entry = model.entries.first(where: { $0.id == selection }) {
                ItemDetailView(entry: entry)
                    .id(entry.id)
            } else {
                Text("Select an item")
                    .foregroundStyle(.secondary)
            }
        }
        // On iPhone, this also leaves the detail screen of a deleted item.
        .onChange(of: model.entries.map(\.id)) { _, ids in
            if let selected = selection, !ids.contains(selected) {
                selection = nil
            }
        }
        .sheet(isPresented: $isAdding) {
            ItemEditorView(entry: nil)
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsView()
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        @Bindable var model = model
        ToolbarItem(placement: .topBarLeading) {
            Button("Lock", systemImage: "lock") {
                Task { await model.lock() }
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if !model.tags.isEmpty {
                Menu("Tags", systemImage: "tag") {
                    Picker("Tags", selection: $model.selectedTag) {
                        Text("All items").tag(String?.none)
                        ForEach(model.tags, id: \.self) { tag in
                            Text(tag).tag(String?.some(tag))
                        }
                    }
                }
            }
            Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
            Button("Add item", systemImage: "plus") { isAdding = true }
        }
    }
}

private struct EntryRow: View {
    let entry: VaultSession.Entry

    var body: some View {
        HStack {
            Label {
                VStack(alignment: .leading) {
                    Text(entry.item.name)
                    if let username = entry.item.username {
                        Text(username)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: entry.item.type == .login ? "key" : "note.text")
            }
            if entry.item.totp != nil {
                Spacer()
                Image(systemName: "clock")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Has a one-time code")
            }
        }
        .tag(entry.id)
    }
}
