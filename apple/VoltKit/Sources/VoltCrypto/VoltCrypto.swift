/// Cryptographic primitives of Volt. See `docs/FORMAT.md`.
public enum VoltCrypto {
    /// Vault format version produced by this code.
    public static let formatVersion: UInt8 = 1
}

/// Errors carry no secret and no detail that would help an attacker.
public enum CryptoError: Error, Equatable {
    /// Wrong key, wrong password, wrong context or tampered data. Deliberately not told apart.
    case openFailed
    case sealFailed
    case invalidParameters
    case invalidPassword
    case invalidRecoveryKey
    case unsupportedVersion
    case derivationFailed
    case secretWiped
}
