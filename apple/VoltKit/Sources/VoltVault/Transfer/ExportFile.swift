import Foundation
import VoltCrypto

/// The KDF parameters of an encrypted export, as written in the file.
private struct ExportDerivation: Codable {
    let algorithm: UInt8
    let memoryKiB: UInt32
    let iterations: UInt32
    let parallelism: UInt8
    let salt: Data

    enum CodingKeys: String, CodingKey {
        case algorithm = "alg"
        case memoryKiB = "m"
        case iterations = "t"
        case parallelism = "p"
        case salt
    }
}

/// The Volt export format. See `docs/FORMAT.md`.
struct ExportFile: Codable {
    static let formatName = "volt-export"
    static let currentVersion: UInt8 = 1

    struct Content: Codable {
        let items: [Item]
    }

    var format = Self.formatName
    var version = Self.currentVersion
    var items: [Item]?
    fileprivate var kdf: ExportDerivation?
    var data: Data?

    static func clear(_ items: [Item]) throws -> Data {
        try encoder().encode(ExportFile(items: items))
    }

    static func encrypted(_ items: [Item], password: SecretBytes, parameters: KDFParameters)
        throws -> Data
    {
        var json = try encoder().encode(Content(items: items))
        defer { json.resetBytes(in: json.indices) }
        let content = SecretBytes(copying: json)
        defer { content.wipe() }
        // A salt of its own, whatever the caller passed.
        let salted = KDFParameters(
            algorithm: parameters.algorithm, memoryKiB: parameters.memoryKiB,
            iterations: parameters.iterations, parallelism: parameters.parallelism)
        let sealed = try ExportCipher.seal(
            content, password: password, parameters: salted, version: currentVersion)
        let kdf = ExportDerivation(
            algorithm: salted.algorithm.rawValue, memoryKiB: salted.memoryKiB,
            iterations: salted.iterations, parallelism: salted.parallelism, salt: salted.salt)
        return try encoder().encode(ExportFile(kdf: kdf, data: sealed))
    }

    /// The items, decrypted with `password` when the file is encrypted.
    static func items(in file: Data, password: SecretBytes?) throws -> [Item] {
        // The version first: a newer layout may not decode at all.
        struct Header: Decodable { let version: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: file) else {
            throw ImportError.invalid
        }
        guard header.version <= currentVersion else { throw ImportError.newerVersion }
        guard let export = try? JSONDecoder().decode(ExportFile.self, from: file) else {
            throw ImportError.invalid
        }
        if let items = export.items { return items }
        guard let kdf = export.kdf, let sealed = export.data,
            let algorithm = KDFParameters.Algorithm(rawValue: kdf.algorithm)
        else { throw ImportError.invalid }
        guard let password else { throw ImportError.passwordRequired }
        let parameters = KDFParameters(
            algorithm: algorithm, memoryKiB: kdf.memoryKiB, iterations: kdf.iterations,
            parallelism: kdf.parallelism,
            salt: kdf.salt)
        do {
            let content = try ExportCipher.open(
                sealed, password: password, parameters: parameters, version: export.version)
            defer { content.wipe() }
            return try content.withUnsafeBytes {
                try JSONDecoder().decode(Content.self, from: Data($0)).items
            }
        } catch CryptoError.openFailed {
            throw ImportError.wrongPassword
        } catch {
            // Decoding errors can quote the content.
            throw ImportError.invalid
        }
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}
