import CryptoKit
import Foundation

/// 128 random bits, written as 28 Crockford base32 characters in 7 groups of 4.
///
/// The last 12 bits are a checksum (the first 12 bits of SHA-256 of the key) that catches typos.
public struct RecoveryKey: Sendable {
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ".utf8)
    private static let secretCount = 16
    private static let symbolCount = 28

    let secret: SecretBytes

    public static func generate() -> RecoveryKey {
        RecoveryKey(secret: .random(count: secretCount))
    }

    init(secret: SecretBytes) {
        self.secret = secret
    }

    /// The text to show to the user, once.
    public func formatted() throws -> String {
        try secret.withUnsafeBytes { bytes in
            let checksum = Self.checksum(bytes)
            var symbols: [UInt8] = []
            var accumulator: UInt32 = 0
            var bits = 0
            func push(_ value: UInt32, width: Int) {
                accumulator = (accumulator << width) | value
                bits += width
                while bits >= 5 {
                    bits -= 5
                    symbols.append(Self.alphabet[Int((accumulator >> bits) & 31)])
                }
                accumulator &= (1 << bits) - 1
            }
            for byte in bytes { push(UInt32(byte), width: 8) }
            push(checksum, width: 12)
            return stride(from: 0, to: symbols.count, by: 4)
                .map { String(symbols[$0..<$0 + 4].map { Character(UnicodeScalar($0)) }) }
                .joined(separator: "-")
        }
    }

    /// Accepts any case, ignores hyphens and spaces, reads O as 0 and I or L as 1.
    public init(parsing text: String) throws {
        var values: [UInt32] = []
        for character in text.uppercased() where character != "-" && !character.isWhitespace {
            let normalized: Character =
                switch character {
                case "O": "0"
                case "I", "L": "1"
                default: character
                }
            guard let ascii = normalized.asciiValue,
                let index = Self.alphabet.firstIndex(of: ascii),
                values.count < Self.symbolCount
            else { throw CryptoError.invalidRecoveryKey }
            values.append(UInt32(index))
        }
        guard values.count == Self.symbolCount else { throw CryptoError.invalidRecoveryKey }

        var accumulator: UInt32 = 0
        var bits = 0
        var next = 0
        let secret = SecretBytes(count: Self.secretCount) { output in
            for value in values {
                accumulator = (accumulator << 5) | value
                bits += 5
                if bits >= 8, next < output.count {
                    bits -= 8
                    output[next] = UInt8((accumulator >> bits) & 0xFF)
                    next += 1
                    accumulator &= (1 << bits) - 1
                }
            }
        }
        // The 12 bits left over are the checksum.
        let expected = try secret.withUnsafeBytes { Self.checksum($0) }
        guard accumulator == expected else { throw CryptoError.invalidRecoveryKey }
        self.secret = secret
    }

    private static func checksum(_ bytes: UnsafeRawBufferPointer) -> UInt32 {
        var hasher = SHA256()
        hasher.update(bufferPointer: bytes)
        let digest = Array(hasher.finalize().prefix(2))
        return (UInt32(digest[0]) << 4) | (UInt32(digest[1]) >> 4)
    }
}
