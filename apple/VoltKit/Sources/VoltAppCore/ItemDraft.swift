import Foundation
import VoltVault

/// The editable form of an item. Fields the editor does not show are kept as they are.
public struct ItemDraft: Equatable, Sendable {
    public var type: Item.Kind
    public var name: String
    public var username: String
    public var password: String
    /// One per line.
    public var urls: String
    /// Separated by commas.
    public var tags: String
    public var notes: String
    private let original: Item?

    public init(_ item: Item? = nil) {
        original = item
        type = item?.type ?? .login
        name = item?.name ?? ""
        username = item?.username ?? ""
        password = item?.password ?? ""
        urls = item?.urls.joined(separator: "\n") ?? ""
        tags = item?.tags.joined(separator: ", ") ?? ""
        notes = item?.notes ?? ""
    }

    public var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func item() -> Item {
        var item = original ?? Item(name: "")
        item.type = type
        item.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // A note has no login fields, even if some were typed before changing the type.
        item.username = type == .login && !username.isEmpty ? username : nil
        item.password = type == .login && !password.isEmpty ? password : nil
        item.urls = type == .login ? Self.split(urls, on: "\n") : []
        item.tags = Self.split(tags, on: ",")
        item.notes = notes.isEmpty ? nil : notes
        return item
    }

    private static func split(_ text: String, on separator: Character) -> [String] {
        text.split { $0 == separator || $0.isNewline }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
