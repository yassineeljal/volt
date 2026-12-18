import Testing
import VoltCrypto

@Test func libsodiumInitializes() {
    #expect(VoltCrypto.isAvailable)
    #expect(VoltCrypto.formatVersion == 1)
}
