import Foundation
import Testing

@testable import VoltCrypto

/// Checks VoltCrypto against the independent Go implementation in `tools/vectors`.
private struct Vectors: Decodable {
    struct Argon: Decodable {
        let password, salt, output: String
        let memoryKiB, iterations: UInt32
    }
    struct Derivation: Decodable {
        let input, info, output: String
    }
    struct Box: Decodable {
        let key, nonce, additionalData, plaintext, sealed: String
    }
    struct Hierarchy: Decodable {
        let password, salt, vaultID, vaultKey, authenticationKey, wrappedVaultKey: String
        let memoryKiB, iterations: UInt32
        let formatVersion: UInt8
    }
    struct Recovery: Decodable {
        let formatted, vaultID, vaultKey, wrappedVaultKey: String
        let formatVersion: UInt8
    }

    struct RecoveryAuth: Decodable {
        let formatted, key: String
    }

    struct Export: Decodable {
        let password, salt, plaintext, nonce, sealed: String
        let memoryKiB, iterations: UInt32
        let version: UInt8
    }

    struct Item: Decodable {
        let vaultKey, vaultID, itemID, plaintext, nonce, blob, tombstone: String
        let revision: UInt64
    }

    let export: Export
    let item: Item
    let argon2id: [Argon]
    let hkdf: [Derivation]
    let aead: [Box]
    let hierarchy: Hierarchy
    let recovery: Recovery
    let recoveryAuth: RecoveryAuth

    static func load() throws -> Vectors {
        let url = try #require(
            Bundle.module.url(
                forResource: "test-vectors", withExtension: "json", subdirectory: "Resources"))
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }
}

private func uuid(hex: String) -> UUID {
    let bytes = [UInt8](Data(hex: hex))
    return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
}

@Test func argon2idMatchesGo() throws {
    let vectors = try Vectors.load().argon2id
    #expect(!vectors.isEmpty)
    for vector in vectors {
        let output = try Libsodium.argon2id(
            password: secret(hex: vector.password),
            salt: Data(hex: vector.salt),
            memoryKiB: vector.memoryKiB,
            iterations: vector.iterations,
            outputCount: 32
        )
        #expect(try output.data == Data(hex: vector.output))
    }
}

@Test func hkdfMatchesGo() throws {
    let vectors = try Vectors.load().hkdf
    #expect(Set(vectors.map(\.info)) == Set(Subkey.allCases.map(\.rawValue)))
    for vector in vectors {
        let purpose = try #require(Subkey(rawValue: vector.info))
        let output = try purpose.derive(from: secret(hex: vector.input))
        #expect(try output.data == Data(hex: vector.output))
    }
}

@Test func aeadMatchesGoInBothDirections() throws {
    let vectors = try Vectors.load().aead
    #expect(!vectors.isEmpty)
    for vector in vectors {
        let key = secret(hex: vector.key)
        let context = Data(hex: vector.additionalData)
        let sealed = try AEAD.seal(
            secret(hex: vector.plaintext), key: key,
            nonce: Data(hex: vector.nonce), additionalData: context)
        #expect(sealed == Data(hex: vector.sealed))

        let opened = try AEAD.open(Data(hex: vector.sealed), key: key, additionalData: context)
        #expect(try opened.data == Data(hex: vector.plaintext))
    }
}

@Test func keyHierarchyMatchesGo() throws {
    let vector = try Vectors.load().hierarchy
    let parameters = KDFParameters(
        memoryKiB: vector.memoryKiB, iterations: vector.iterations, salt: Data(hex: vector.salt))
    let keys = try KeyHierarchy.deriveMasterKeys(
        password: secret(hex: vector.password), parameters: parameters)
    #expect(try keys.authenticationKey.data == Data(hex: vector.authenticationKey))

    let vaultKey = try KeyHierarchy.unwrapVaultKey(
        Data(hex: vector.wrappedVaultKey), with: keys, vaultID: uuid(hex: vector.vaultID),
        formatVersion: vector.formatVersion, parameters: parameters)
    #expect(try vaultKey.data == Data(hex: vector.vaultKey))
}

@Test func recoveryKeyMatchesGo() throws {
    let vector = try Vectors.load().recovery
    let recovery = try RecoveryKey(parsing: vector.formatted)
    #expect(try recovery.formatted() == vector.formatted)

    let vaultKey = try KeyHierarchy.unwrapVaultKey(
        Data(hex: vector.wrappedVaultKey), with: recovery, vaultID: uuid(hex: vector.vaultID),
        formatVersion: vector.formatVersion)
    #expect(try vaultKey.data == Data(hex: vector.vaultKey))
}

@Test func itemBlobMatchesGoInBothDirections() throws {
    let vector = try Vectors.load().item
    let key = try Subkey.itemEncryption.derive(from: secret(hex: vector.vaultKey))
    let context = ItemContext(
        vaultID: uuid(hex: vector.vaultID), itemID: uuid(hex: vector.itemID),
        revision: vector.revision)

    let blob = try ItemCipher.seal(
        secret(hex: vector.plaintext), itemKey: key, nonce: Data(hex: vector.nonce),
        context: context)
    #expect(blob == Data(hex: vector.blob))

    let opened = try ItemCipher.open(Data(hex: vector.blob), itemKey: key, context: context)
    #expect(try opened.data == Data(hex: vector.plaintext))
}

@Test func tombstoneMatchesGoAndIsNotALiveBlob() throws {
    let vector = try Vectors.load().item
    let key = try Subkey.itemEncryption.derive(from: secret(hex: vector.vaultKey))
    func context(isDeleted: Bool) -> ItemContext {
        ItemContext(
            vaultID: uuid(hex: vector.vaultID), itemID: uuid(hex: vector.itemID),
            revision: vector.revision, isDeleted: isDeleted)
    }

    let tombstone = try ItemCipher.seal(
        secret(hex: vector.plaintext), itemKey: key, nonce: Data(hex: vector.nonce),
        context: context(isDeleted: true))
    #expect(tombstone == Data(hex: vector.tombstone))

    #expect(throws: CryptoError.openFailed) {
        try ItemCipher.open(Data(hex: vector.blob), itemKey: key, context: context(isDeleted: true))
    }
    #expect(throws: CryptoError.openFailed) {
        try ItemCipher.open(tombstone, itemKey: key, context: context(isDeleted: false))
    }
}

@Test func recoveryAuthenticationKeyMatchesGo() throws {
    let vector = try Vectors.load().recoveryAuth
    let key = try KeyHierarchy.recoveryAuthenticationKey(
        for: RecoveryKey(parsing: vector.formatted))
    #expect(try key.data == Data(hex: vector.key))
}

@Test func encryptedExportMatchesGo() throws {
    let vector = try Vectors.load().export
    let parameters = KDFParameters(
        memoryKiB: vector.memoryKiB, iterations: vector.iterations, salt: Data(hex: vector.salt))

    let opened = try ExportCipher.open(
        Data(hex: vector.sealed), password: secret(hex: vector.password),
        parameters: parameters, version: vector.version)
    #expect(try opened.data == Data(hex: vector.plaintext))

    #expect(throws: CryptoError.openFailed) {
        try ExportCipher.open(
            Data(hex: vector.sealed), password: secret(hex: vector.password),
            parameters: parameters, version: vector.version + 1)
    }
}
