import Foundation
import VoltCrypto

/// How an export file is protected.
public enum ExportProtection: Sendable {
    case encrypted(password: SecretBytes, parameters: KDFParameters)
    /// Readable by anyone who gets the file.
    case cleartext
}

public struct ExportResult: Equatable, Sendable {
    public let file: Data
    public let itemCount: Int
    /// Damaged items, which are not in the file.
    public let damagedCount: Int
}

public struct ImportSummary: Equatable, Sendable {
    public let added: Int
    public let skipped: Int

    public init(added: Int, skipped: Int) {
        self.added = added
        self.skipped = skipped
    }
}

extension VaultSession {
    /// Needs the master password again, even though the vault is unlocked.
    public func export(masterPassword: SecretBytes, as protection: ExportProtection) throws
        -> ExportResult
    {
        let contents = try contents()
        try verifyPassword(masterPassword)
        let items = contents.entries.map(\.item)
        let file =
            switch protection {
            case .encrypted(let password, let parameters):
                try ExportFile.encrypted(items, password: password, parameters: parameters)
            case .cleartext:
                try ExportFile.clear(items)
            }
        return ExportResult(
            file: file, itemCount: items.count, damagedCount: contents.corrupted.count)
    }

    /// Adds every item of the file, or none. `password` is for an encrypted Volt export.
    public func importItems(from file: Data, password: SecretBytes? = nil) throws -> ImportSummary {
        // Before reading anything: no point in deriving a key for a locked vault.
        guard isUnlocked else { throw VaultError.locked }
        let result = try Importer.read(file, password: password)
        try add(contentsOf: result.items)
        return ImportSummary(added: result.items.count, skipped: result.skipped)
    }
}
