import Foundation

/// Vault: encrypted storage and unlocked session. See `docs/FORMAT.md`.
public enum VoltVault {}

/// Errors carry no secret. Decryption failures of the keys surface as `CryptoError`.
public enum VaultError: Error, Equatable {
    case alreadyExists
    case noVault
    case locked
    case itemNotFound
    /// The item does not decrypt or does not decode.
    case corruptedItem(UUID)
    /// The stored records are not readable.
    case corruptedStore
}
