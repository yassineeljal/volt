import Foundation
import VoltCrypto

/// Why a file cannot be imported. No case carries any of its content.
public enum ImportError: Error, Equatable, Sendable {
    case tooLarge
    case unrecognized
    case invalid
    case newerVersion
    case passwordRequired
    case wrongPassword
    /// Encrypted by another password manager, which Volt cannot open.
    case encryptedElsewhere
}

public struct ImportResult: Equatable, Sendable {
    public let items: [Item]
    /// Entries of a kind Volt does not store, such as payment cards.
    public let skipped: Int
}

/// Reads a Volt export, an unencrypted Bitwarden JSON export or a Chrome CSV export.
public enum Importer {
    public static let maximumSize = 10 * 1024 * 1024

    public static func read(_ file: Data, password: SecretBytes? = nil) throws -> ImportResult {
        guard file.count <= maximumSize else { throw ImportError.tooLarge }
        var file = file
        if file.starts(with: [0xef, 0xbb, 0xbf]) {
            file = Data(file.dropFirst(3))
        }
        let blank: Set<UInt8> = [0x20, 0x09, 0x0a, 0x0d]
        guard file.first(where: { !blank.contains($0) }) == UInt8(ascii: "{") else {
            return try chrome(file)
        }
        struct Probe: Decodable {
            let format: String?
            let encrypted: Bool?
        }
        guard let probe = try? JSONDecoder().decode(Probe.self, from: file) else {
            throw ImportError.invalid
        }
        if probe.format == ExportFile.formatName {
            return ImportResult(
                items: try ExportFile.items(in: file, password: password), skipped: 0)
        }
        if probe.encrypted == true {
            throw ImportError.encryptedElsewhere
        }
        return try Bitwarden.read(file)
    }

    private static func chrome(_ file: Data) throws -> ImportResult {
        guard let text = String(data: file, encoding: .utf8), let records = CSV.records(text),
            let header = records.first?.map({ $0.lowercased() })
        else { throw ImportError.unrecognized }
        guard let name = header.firstIndex(of: "name"), let url = header.firstIndex(of: "url"),
            let username = header.firstIndex(of: "username"),
            let password = header.firstIndex(of: "password")
        else { throw ImportError.unrecognized }
        let note = header.firstIndex(of: "note")

        var items: [Item] = []
        for record in records.dropFirst() {
            // A row with a different width has lost its columns: refuse rather than guess.
            guard record.count == header.count else { throw ImportError.invalid }
            let address = record[url]
            let notes = note.map { record[$0] } ?? ""
            items.append(
                Item(
                    name: title(record[name], url: address),
                    username: record[username].nonEmpty,
                    password: record[password].nonEmpty,
                    urls: address.isEmpty ? [] : [address],
                    notes: notes.nonEmpty))
        }
        return ImportResult(items: items, skipped: 0)
    }

    /// A name for an entry that came without one.
    static func title(_ name: String, url: String) -> String {
        name.nonEmpty ?? URL(string: url)?.host() ?? url.nonEmpty ?? "Untitled"
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
