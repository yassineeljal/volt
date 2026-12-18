import Foundation

/// What an item blob is bound to: it only opens with the same four values.
public struct ItemContext: Equatable, Sendable {
    public let vaultID: UUID
    public let itemID: UUID
    public let revision: UInt64
    /// A tombstone. Authenticated, so that a server cannot forge a deletion.
    public let isDeleted: Bool

    public init(vaultID: UUID, itemID: UUID, revision: UInt64, isDeleted: Bool = false) {
        self.vaultID = vaultID
        self.itemID = itemID
        self.revision = revision
        self.isDeleted = isDeleted
    }
}

/// Item blobs: `format version (1) ‖ sealed box`.
public enum ItemCipher {
    public static func seal(_ content: SecretBytes, itemKey: SecretBytes, context: ItemContext)
        throws -> Data
    {
        let version = VoltCrypto.formatVersion
        let sealed = try AEAD.seal(
            content, key: itemKey, additionalData: additionalData(context, version: version))
        return Data([version]) + sealed
    }

    /// Internal so that only tests can choose a nonce.
    static func seal(
        _ content: SecretBytes, itemKey: SecretBytes, nonce: Data, context: ItemContext
    ) throws -> Data {
        let version = VoltCrypto.formatVersion
        let sealed = try AEAD.seal(
            content, key: itemKey, nonce: nonce,
            additionalData: additionalData(context, version: version))
        return Data([version]) + sealed
    }

    public static func open(_ blob: Data, itemKey: SecretBytes, context: ItemContext) throws
        -> SecretBytes
    {
        guard let version = blob.first else { throw CryptoError.openFailed }
        guard version <= VoltCrypto.formatVersion else { throw CryptoError.unsupportedVersion }
        return try AEAD.open(
            Data(blob.dropFirst()), key: itemKey,
            additionalData: additionalData(context, version: version))
    }

    private static func additionalData(_ context: ItemContext, version: UInt8) -> Data {
        AdditionalData.item(
            vaultID: context.vaultID, formatVersion: version, itemID: context.itemID,
            revision: context.revision, isDeleted: context.isDeleted)
    }
}
