import CryptoKit
import Foundation

/// HKDF-SHA256 subkeys with an empty salt. One `info` string per use.
public enum Subkey: String, CaseIterable, Sendable {
    case vaultKeyWrap = "vk-wrap/v1"
    case authentication = "auth/v1"
    case itemEncryption = "item-enc/v1"
    case recoveryWrap = "recovery/v1"
    case recoveryAuthentication = "recovery-auth/v1"
    case export = "export/v1"

    public func derive(from inputKey: SecretBytes) throws -> SecretBytes {
        let derived = try inputKey.withUnsafeBytes { bytes in
            HKDF<SHA256>.deriveKey(
                inputKeyMaterial: SymmetricKey(data: bytes),
                info: Data(rawValue.utf8),
                outputByteCount: Libsodium.keyCount
            )
        }
        return derived.withUnsafeBytes { SecretBytes(copying: $0) }
    }
}
