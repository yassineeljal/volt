import Foundation
import Testing

@testable import VoltCrypto

@Test func secretsNeverAppearInText() {
    let sentinel = "SENTINEL-4242"
    let value = SecretBytes(copying: Array(sentinel.utf8))
    var dumped = ""
    dump(value, to: &dumped)
    let keys = MasterKeys(wrappingKey: value, authenticationKey: value)

    let rendered = [
        "\(value)", String(describing: value), String(reflecting: value), dumped,
        "\(keys)", String(reflecting: keys),
    ]
    for text in rendered {
        #expect(!text.contains("SENTINEL"))
        #expect(!text.contains("83"))  // "S" as a decimal byte
    }
}

@Test func wipeZeroesMemoryAndForbidsAccess() throws {
    let value = SecretBytes.random(count: 32)
    #expect(!value.isZeroFilled)

    value.wipe()

    #expect(value.isWiped)
    #expect(value.isZeroFilled)
    #expect(throws: CryptoError.secretWiped) { try value.data }
}

@Test func equalityComparesContent() throws {
    let value = SecretBytes(copying: [1, 2, 3])
    #expect(try value.isEqual(to: value))
    #expect(try value.isEqual(to: SecretBytes(copying: [1, 2, 3])))
    #expect(try !value.isEqual(to: SecretBytes(copying: [1, 2, 4])))
    #expect(try !value.isEqual(to: SecretBytes(copying: [1, 2])))
}

@Test func passwordIsUnicodeNormalized() throws {
    let composed = try SecretBytes.password("caf\u{00E9}")
    let decomposed = try SecretBytes.password("cafe\u{0301}")
    #expect(try composed.isEqual(to: decomposed))
    #expect(throws: CryptoError.invalidPassword) { try SecretBytes.password("") }
}
