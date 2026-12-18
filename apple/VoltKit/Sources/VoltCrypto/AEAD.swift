import Foundation

/// XChaCha20-Poly1305. A sealed box is `nonce (24) ‖ ciphertext ‖ tag (16)`.
public enum AEAD {
    /// Encrypts with a fresh random nonce.
    public static func seal(_ plaintext: SecretBytes, key: SecretBytes, additionalData: Data) throws
        -> Data
    {
        try seal(
            plaintext,
            key: key,
            nonce: Libsodium.randomData(count: Libsodium.nonceCount),
            additionalData: additionalData
        )
    }

    /// Internal so that only tests can choose a nonce: reusing one breaks the encryption.
    static func seal(
        _ plaintext: SecretBytes,
        key: SecretBytes,
        nonce: Data,
        additionalData: Data
    ) throws -> Data {
        let ciphertext = try Libsodium.encrypt(
            plaintext, key: key, nonce: nonce, additionalData: additionalData)
        return nonce + ciphertext
    }

    public static func open(_ sealed: Data, key: SecretBytes, additionalData: Data) throws
        -> SecretBytes
    {
        guard sealed.count >= Libsodium.nonceCount + Libsodium.tagCount else {
            throw CryptoError.openFailed
        }
        return try Libsodium.decrypt(
            Data(sealed.dropFirst(Libsodium.nonceCount)),
            key: key,
            nonce: Data(sealed.prefix(Libsodium.nonceCount)),
            additionalData: additionalData
        )
    }
}
