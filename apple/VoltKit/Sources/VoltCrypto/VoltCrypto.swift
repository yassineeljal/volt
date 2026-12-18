import Sodium

/// Cryptographic primitives of Volt (implemented in sprint 1).
public enum VoltCrypto {
    /// Vault format version produced by this code.
    public static let formatVersion: UInt8 = 1

    /// True if libsodium initializes correctly.
    public static var isAvailable: Bool {
        let sodium = Sodium()
        return sodium.randomBytes.buf(length: 1) != nil
    }
}
