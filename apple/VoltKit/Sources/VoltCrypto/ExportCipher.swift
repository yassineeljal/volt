import Foundation

/// The encrypted part of an export file: a sealed box under a key derived from its own password.
public enum ExportCipher {
    public static func seal(
        _ content: SecretBytes, password: SecretBytes, parameters: KDFParameters, version: UInt8
    ) throws -> Data {
        let key = try key(password: password, parameters: parameters)
        defer { key.wipe() }
        return try AEAD.seal(
            content, key: key,
            additionalData: AdditionalData.export(version: version, parameters: parameters))
    }

    /// Rejects parameters outside the policy before deriving anything.
    public static func open(
        _ sealed: Data, password: SecretBytes, parameters: KDFParameters, version: UInt8
    ) throws -> SecretBytes {
        let key = try key(password: password, parameters: parameters)
        defer { key.wipe() }
        return try AEAD.open(
            sealed, key: key,
            additionalData: AdditionalData.export(version: version, parameters: parameters))
    }

    private static func key(password: SecretBytes, parameters: KDFParameters) throws -> SecretBytes
    {
        try parameters.validate()
        let root = try Libsodium.argon2id(
            password: password,
            salt: parameters.salt,
            memoryKiB: parameters.memoryKiB,
            iterations: parameters.iterations,
            outputCount: Libsodium.keyCount
        )
        defer { root.wipe() }
        return try Subkey.export.derive(from: root)
    }
}
