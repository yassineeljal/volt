import Foundation
import VoltCrypto

/// What is stored about the vault. Nothing here is secret in clear.
public struct VaultMeta: Equatable, Sendable {
    public var formatVersion: UInt8
    public var vaultID: UUID
    public var createdAt: Date
    public var parameters: KDFParameters
    public var wrappedVaultKey: Data
    public var wrappedVaultKeyRecovery: Data
    public var deviceID: UUID
}

/// An encrypted item with the metadata visible without the key.
public struct StoredItem: Equatable, Sendable {
    public var id: UUID
    /// Incremented on every local change. Part of the AAD of `blob`.
    public var revision: UInt64
    /// Last revision known by the server.
    public var serverRevision: UInt64?
    public var blob: Data
    public var updatedAt: Date
    public var isDeleted: Bool
    /// To push to the server.
    public var isDirty: Bool
}

/// Persistence of the encrypted vault.
///
/// Calls are synchronous so that `VaultSession` never suspends between reading and writing.
public protocol Store: Sendable {
    func meta() throws -> VaultMeta?
    /// All items, deleted ones included.
    func items() throws -> [StoredItem]
    func item(id: UUID) throws -> StoredItem?
    /// Inserts or replaces, all or nothing. A nil `meta` leaves the stored one unchanged.
    func write(meta: VaultMeta?, items: [StoredItem]) throws
}
