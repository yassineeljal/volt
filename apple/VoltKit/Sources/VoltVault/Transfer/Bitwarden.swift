import Foundation

/// The unencrypted JSON export of Bitwarden. Logins and secure notes are read.
enum Bitwarden {
    private struct Export: Decodable {
        let folders: [Folder]?
        let items: [Entry]
    }

    private struct Folder: Decodable {
        let id: String?
        let name: String?
    }

    private struct Entry: Decodable {
        let type: Int
        let name: String?
        let notes: String?
        let folderId: String?
        let login: Login?
        let fields: [Field]?
        let passwordHistory: [Former]?
        let creationDate: String?
    }

    private struct Login: Decodable {
        let username: String?
        let password: String?
        let totp: String?
        let uris: [Address]?
    }

    private struct Address: Decodable {
        let uri: String?
    }

    private struct Field: Decodable {
        let name: String?
        let value: String?
        let type: Int?
    }

    private struct Former: Decodable {
        let password: String?
        let lastUsedDate: String?
    }

    private enum EntryType: Int {
        case login = 1
        case note = 2
    }

    private static let hiddenField = 1

    static func read(_ file: Data) throws -> ImportResult {
        // Decoding errors can quote the content, so none of them leaves this function.
        guard let export = try? JSONDecoder().decode(Export.self, from: file) else {
            throw ImportError.invalid
        }
        var folders: [String: String] = [:]
        for folder in export.folders ?? [] {
            if let id = folder.id, let name = folder.name { folders[id] = name }
        }
        let items = export.items.compactMap { item($0, folders: folders) }
        return ImportResult(items: items, skipped: export.items.count - items.count)
    }

    private static func item(_ entry: Entry, folders: [String: String]) -> Item? {
        guard let type = EntryType(rawValue: entry.type) else { return nil }
        let login = type == .login ? entry.login : nil
        let urls = login?.uris?.compactMap { $0.uri?.nonEmpty } ?? []
        let fields = (entry.fields ?? []).compactMap { field -> CustomField? in
            // Linked fields have no value of their own.
            guard let value = field.value else { return nil }
            return CustomField(
                key: field.name ?? "", value: value, isHidden: field.type == hiddenField)
        }
        let history = (entry.passwordHistory ?? []).compactMap { former -> PreviousPassword? in
            guard let value = former.password?.nonEmpty else { return nil }
            return PreviousPassword(value: value, changedAt: seconds(former.lastUsedDate) ?? 0)
        }
        return Item(
            type: type == .login ? .login : .note,
            name: Importer.title(entry.name ?? "", url: urls.first ?? ""),
            username: login?.username?.nonEmpty,
            password: login?.password?.nonEmpty,
            urls: urls,
            notes: entry.notes?.nonEmpty,
            totp: login?.totp?.nonEmpty,
            tags: entry.folderId.flatMap { folders[$0]?.nonEmpty }.map { [$0] } ?? [],
            custom: fields,
            passwordHistory: Array(
                history.sorted { $0.changedAt > $1.changedAt }.prefix(Item.passwordHistoryLimit)),
            createdAt: seconds(entry.creationDate) ?? Int64(Date().timeIntervalSince1970))
    }

    /// Unix seconds of an ISO 8601 date, with or without fractions.
    private static func seconds(_ text: String?) -> Int64? {
        guard let text else { return nil }
        let date =
            (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: Date.ISO8601FormatStyle()))
        return date.map { Int64($0.timeIntervalSince1970) }
    }
}
