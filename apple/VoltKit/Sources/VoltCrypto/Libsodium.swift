import Clibsodium
import Foundation

/// Thin wrappers over the libsodium C API.
///
/// The Swift layer of swift-sodium is not used: it copies passwords into arrays that are never
/// wiped, and it does not let a nonce be injected, which test vectors need.
enum Libsodium {
    static let keyCount = Int(crypto_aead_xchacha20poly1305_ietf_keybytes())
    static let nonceCount = Int(crypto_aead_xchacha20poly1305_ietf_npubbytes())
    static let tagCount = Int(crypto_aead_xchacha20poly1305_ietf_abytes())

    private static let isReady = sodium_init() >= 0

    private static func requireReady() {
        // There is no safe fallback without a working crypto library.
        precondition(isReady, "libsodium failed to initialize")
    }

    static func randomize(_ buffer: UnsafeMutableRawBufferPointer) {
        requireReady()
        guard let base = buffer.baseAddress else { return }
        randombytes_buf(base, buffer.count)
    }

    static func randomData(count: Int) -> Data {
        var data = Data(count: count)
        data.withUnsafeMutableBytes { randomize($0) }
        return data
    }

    static func zero(_ buffer: UnsafeMutableRawBufferPointer) {
        guard let base = buffer.baseAddress else { return }
        sodium_memzero(base, buffer.count)
    }

    static func constantTimeEquals(_ lhs: UnsafeRawBufferPointer, _ rhs: UnsafeRawBufferPointer)
        -> Bool
    {
        guard lhs.count == rhs.count, let left = lhs.baseAddress, let right = rhs.baseAddress else {
            return lhs.count == rhs.count && lhs.isEmpty
        }
        return sodium_memcmp(left, right, lhs.count) == 0
    }

    /// Argon2id v1.3 with parallelism 1. No policy check here: see `KDFParameters.validate()`.
    static func argon2id(
        password: SecretBytes,
        salt: Data,
        memoryKiB: UInt32,
        iterations: UInt32,
        outputCount: Int
    ) throws -> SecretBytes {
        requireReady()
        guard salt.count == Int(crypto_pwhash_saltbytes()) else {
            throw CryptoError.invalidParameters
        }
        let saltBytes = [UInt8](salt)
        return try SecretBytes(count: outputCount) { output in
            try password.withUnsafeBytes { input in
                let status = crypto_pwhash(
                    output.bindMemory(to: UInt8.self).baseAddress!,
                    UInt64(output.count),
                    input.bindMemory(to: CChar.self).baseAddress!,
                    UInt64(input.count),
                    saltBytes,
                    UInt64(iterations),
                    Int(memoryKiB) * 1024,
                    crypto_pwhash_alg_argon2id13()
                )
                guard status == 0 else { throw CryptoError.derivationFailed }
            }
        }
    }

    /// Returns ciphertext followed by the tag. The nonce is not included.
    static func encrypt(
        _ plaintext: SecretBytes,
        key: SecretBytes,
        nonce: Data,
        additionalData: Data
    ) throws -> Data {
        requireReady()
        guard key.count == keyCount, nonce.count == nonceCount else {
            throw CryptoError.invalidParameters
        }
        let nonceBytes = [UInt8](nonce)
        let adBytes = [UInt8](additionalData)
        var output = [UInt8](repeating: 0, count: plaintext.count + tagCount)
        try plaintext.withUnsafeBytes { message in
            try key.withUnsafeBytes { keyBytes in
                let status = crypto_aead_xchacha20poly1305_ietf_encrypt(
                    &output,
                    nil,
                    message.bindMemory(to: UInt8.self).baseAddress,
                    UInt64(message.count),
                    adBytes,
                    UInt64(adBytes.count),
                    nil,
                    nonceBytes,
                    keyBytes.bindMemory(to: UInt8.self).baseAddress!
                )
                guard status == 0 else { throw CryptoError.sealFailed }
            }
        }
        return Data(output)
    }

    static func decrypt(
        _ ciphertext: Data,
        key: SecretBytes,
        nonce: Data,
        additionalData: Data
    ) throws -> SecretBytes {
        requireReady()
        guard key.count == keyCount, nonce.count == nonceCount, ciphertext.count >= tagCount else {
            throw CryptoError.openFailed
        }
        let input = [UInt8](ciphertext)
        let nonceBytes = [UInt8](nonce)
        let adBytes = [UInt8](additionalData)
        return try SecretBytes(count: input.count - tagCount) { output in
            try key.withUnsafeBytes { keyBytes in
                let status = crypto_aead_xchacha20poly1305_ietf_decrypt(
                    output.bindMemory(to: UInt8.self).baseAddress,
                    nil,
                    nil,
                    input,
                    UInt64(input.count),
                    adBytes,
                    UInt64(adBytes.count),
                    nonceBytes,
                    keyBytes.bindMemory(to: UInt8.self).baseAddress!
                )
                guard status == 0 else { throw CryptoError.openFailed }
            }
        }
    }
}
