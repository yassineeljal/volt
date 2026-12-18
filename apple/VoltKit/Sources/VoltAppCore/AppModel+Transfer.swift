import Foundation
import VoltCrypto
import VoltVault

extension AppModel.Failure {
    init(_ error: ImportError) {
        self =
            switch error {
            case .wrongPassword, .passwordRequired: .wrongPassword
            case .unrecognized: .importUnrecognized
            case .invalid: .importDamaged
            case .tooLarge: .importTooLarge
            case .newerVersion: .importTooNew
            case .encryptedElsewhere: .importEncryptedElsewhere
            }
    }
}

extension AppModel {
    public enum ImportOutcome: Equatable, Sendable {
        case imported(ImportSummary)
        /// An encrypted Volt export: ask for its password and call again.
        case passwordRequired
    }

    /// The content of a file the user picked. Nil, with `failure` set, if it cannot be read.
    public func readImportFile(at url: URL) async -> Data? {
        failure = nil
        let read = Task.detached { () throws -> Data in
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            // `URL` caches these values: ask the file system again.
            var file = url
            file.removeAllCachedResourceValues()
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= Importer.maximumSize else { throw ImportError.tooLarge }
            return try Data(contentsOf: url)
        }
        do {
            return try await read.value
        } catch let error as ImportError {
            failure = Failure(error)
        } catch {
            failure = .storage
        }
        return nil
    }

    public func importItems(from file: Data, password: String? = nil) async -> ImportOutcome? {
        var outcome: ImportOutcome?
        await run {
            do {
                let summary = try await self.session.importItems(
                    from: file, password: password.map { try SecretBytes.password($0) })
                outcome = .imported(summary)
                try await self.reload()
            } catch ImportError.passwordRequired {
                outcome = .passwordRequired
            }
        }
        return outcome
    }

    /// A nil `exportPassword` gives a cleartext file. The master password is checked either way.
    public func export(
        masterPassword: String, exportPassword: String?, confirmation: String
    ) async -> ExportResult? {
        if let exportPassword, !accepts(exportPassword, confirmation: confirmation) {
            return nil
        }
        var result: ExportResult?
        await run {
            let protection: ExportProtection
            if let exportPassword {
                protection = .encrypted(
                    password: try SecretBytes.password(exportPassword),
                    parameters: try await self.newParameters())
            } else {
                protection = .cleartext
            }
            result = try await self.session.export(
                masterPassword: SecretBytes.password(masterPassword), as: protection)
        }
        return result
    }
}
