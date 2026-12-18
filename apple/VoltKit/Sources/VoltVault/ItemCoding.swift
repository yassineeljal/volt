import Foundation
import VoltCrypto

/// JSON form of an item. Intermediate buffers are wiped where Foundation allows it.
enum ItemCoding {
    static func encode(_ item: Item) throws -> SecretBytes {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var json = try encoder.encode(item)
        defer { json.resetBytes(in: json.indices) }
        return SecretBytes(copying: json)
    }

    static func decode(_ content: SecretBytes) throws -> Item {
        try content.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress, !bytes.isEmpty else {
                throw CryptoError.openFailed
            }
            // Borrows the secret buffer instead of copying it.
            let json = Data(
                bytesNoCopy: UnsafeMutableRawPointer(mutating: base), count: bytes.count,
                deallocator: .none)
            return try JSONDecoder().decode(Item.self, from: json)
        }
    }
}
