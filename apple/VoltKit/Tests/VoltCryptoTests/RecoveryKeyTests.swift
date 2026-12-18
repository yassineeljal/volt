import Foundation
import Testing

@testable import VoltCrypto

@Test func formattedKeyRoundTrips() throws {
    for _ in 0..<200 {
        let key = RecoveryKey.generate()
        let text = try key.formatted()
        #expect(text.count == 34)
        #expect(text.split(separator: "-").map(\.count) == Array(repeating: 4, count: 7))
        #expect(try RecoveryKey(parsing: text).secret.isEqual(to: key.secret))
    }
}

@Test func parsingForgivesCommonTranscriptionMistakes() throws {
    let key = RecoveryKey(secret: SecretBytes(copying: [UInt8](repeating: 0, count: 16)))
    let text = try key.formatted()
    let sloppy = " " + text.lowercased().replacingOccurrences(of: "0", with: "o") + "\n"
    #expect(try RecoveryKey(parsing: sloppy).secret.isEqual(to: key.secret))
}

@Test func checksumCatchesSingleCharacterTypos() throws {
    let key = RecoveryKey(secret: SecretBytes(copying: Array(UInt8(0)..<16)))
    var characters = Array(try key.formatted())
    var accepted = 0
    var tried = 0
    for index in characters.indices where characters[index] != "-" {
        let original = characters[index]
        for replacement in "0123456789ABCDEFGHJKMNPQRSTVWXYZ" where replacement != original {
            characters[index] = replacement
            tried += 1
            if (try? RecoveryKey(parsing: String(characters))) != nil { accepted += 1 }
        }
        characters[index] = original
    }
    // A 12-bit checksum lets through about 1 in 4096.
    #expect(tried == 28 * 31)
    #expect(accepted <= 3)
}

@Test(arguments: [
    "", "ABCD", "U000-0000-0000-0000-0000-0000-0000",
    String(repeating: "0", count: 29), "é000-0000-0000-0000-0000-0000-0000",
    String(repeating: "Z", count: 10_000),
])
func malformedRecoveryKeysAreRejected(text: String) {
    #expect(throws: CryptoError.invalidRecoveryKey) { try RecoveryKey(parsing: text) }
}
