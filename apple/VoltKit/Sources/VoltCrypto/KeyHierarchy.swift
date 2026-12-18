import Foundation

/// The two keys derived from the master password. The KEK itself is not kept.
public struct MasterKeys: Sendable {
    /// Wraps the vault key. Never leaves the device.
    public let wrappingKey: SecretBytes
    /// Sent to the sync server to authenticate.
    public let authenticationKey: SecretBytes

    public func wipe() {
        wrappingKey.wipe()
        authenticationKey.wipe()
    }
}

/// password → KEK → subkeys; the wrapping subkey protects the random vault key (VK).
public enum KeyHierarchy {
    public static func deriveMasterKeys(password: SecretBytes, parameters: KDFParameters) throws
        -> MasterKeys
    {
        try parameters.validate()
        let kek = try Libsodium.argon2id(
            password: password,
            salt: parameters.salt,
            memoryKiB: parameters.memoryKiB,
            iterations: parameters.iterations,
            outputCount: Libsodium.keyCount
        )
        return try masterKeys(consuming: kek)
    }

    /// Derives the subkeys and wipes `kek`.
    static func masterKeys(consuming kek: SecretBytes) throws -> MasterKeys {
        defer { kek.wipe() }
        return MasterKeys(
            wrappingKey: try Subkey.vaultKeyWrap.derive(from: kek),
            authenticationKey: try Subkey.authentication.derive(from: kek)
        )
    }

    /// Sent to the sync server to reset a forgotten password from a new device. It does not open
    /// the vault: that takes the recovery key itself.
    public static func recoveryAuthenticationKey(for recoveryKey: RecoveryKey) throws -> SecretBytes
    {
        try Subkey.recoveryAuthentication.derive(from: recoveryKey.secret)
    }

    public static func generateVaultKey() -> SecretBytes {
        .random(count: Libsodium.keyCount)
    }

    /// Also used to change the password: derive new master keys and wrap the same vault key.
    public static func wrap(
        vaultKey: SecretBytes,
        with masterKeys: MasterKeys,
        vaultID: UUID,
        parameters: KDFParameters
    ) throws -> Data {
        try AEAD.seal(
            vaultKey,
            key: masterKeys.wrappingKey,
            additionalData: AdditionalData.vaultKeyWrap(
                vaultID: vaultID,
                formatVersion: VoltCrypto.formatVersion,
                parameters: parameters
            )
        )
    }

    public static func unwrapVaultKey(
        _ wrapped: Data,
        with masterKeys: MasterKeys,
        vaultID: UUID,
        formatVersion: UInt8,
        parameters: KDFParameters
    ) throws -> SecretBytes {
        try requireSupported(formatVersion)
        return try AEAD.open(
            wrapped,
            key: masterKeys.wrappingKey,
            additionalData: AdditionalData.vaultKeyWrap(
                vaultID: vaultID, formatVersion: formatVersion, parameters: parameters)
        )
    }

    public static func wrap(vaultKey: SecretBytes, with recoveryKey: RecoveryKey, vaultID: UUID)
        throws -> Data
    {
        try AEAD.seal(
            vaultKey,
            key: Subkey.recoveryWrap.derive(from: recoveryKey.secret),
            additionalData: AdditionalData.vaultKeyRecovery(
                vaultID: vaultID, formatVersion: VoltCrypto.formatVersion)
        )
    }

    public static func unwrapVaultKey(
        _ wrapped: Data,
        with recoveryKey: RecoveryKey,
        vaultID: UUID,
        formatVersion: UInt8
    ) throws -> SecretBytes {
        try requireSupported(formatVersion)
        return try AEAD.open(
            wrapped,
            key: Subkey.recoveryWrap.derive(from: recoveryKey.secret),
            additionalData: AdditionalData.vaultKeyRecovery(
                vaultID: vaultID, formatVersion: formatVersion)
        )
    }

    private static func requireSupported(_ formatVersion: UInt8) throws {
        guard formatVersion <= VoltCrypto.formatVersion else {
            throw CryptoError.unsupportedVersion
        }
    }
}
