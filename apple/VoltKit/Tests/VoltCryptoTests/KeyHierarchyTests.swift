import Foundation
import Testing

@testable import VoltCrypto

private struct Vault {
    let password = SecretBytes.random(count: 20)
    let parameters = floorParameters()
    let vaultID = UUID()
    let vaultKey = KeyHierarchy.generateVaultKey()
    let wrapped: Data

    init() throws {
        let keys = try KeyHierarchy.deriveMasterKeys(password: password, parameters: parameters)
        wrapped = try KeyHierarchy.wrap(
            vaultKey: vaultKey, with: keys, vaultID: vaultID, parameters: parameters)
    }

    func open(
        password: SecretBytes? = nil,
        parameters: KDFParameters? = nil,
        vaultID: UUID? = nil,
        formatVersion: UInt8 = VoltCrypto.formatVersion
    ) throws -> SecretBytes {
        let parameters = parameters ?? self.parameters
        let keys = try KeyHierarchy.deriveMasterKeys(
            password: password ?? self.password, parameters: parameters)
        return try KeyHierarchy.unwrapVaultKey(
            wrapped,
            with: keys,
            vaultID: vaultID ?? self.vaultID,
            formatVersion: formatVersion,
            parameters: parameters
        )
    }
}

@Test func reopeningGivesTheSameVaultKey() throws {
    let vault = try Vault()
    #expect(try vault.open().isEqual(to: vault.vaultKey))
}

@Test func wrongPasswordFailsWithAGenericError() throws {
    let vault = try Vault()
    #expect(throws: CryptoError.openFailed) { try vault.open(password: .random(count: 20)) }
}

@Test func modifiedParametersOrContextFailToOpen() throws {
    let vault = try Vault()
    let original = vault.parameters
    let modified = [
        KDFParameters(
            memoryKiB: original.memoryKiB + 1024, iterations: 2, salt: original.salt),
        KDFParameters(memoryKiB: original.memoryKiB, iterations: 3, salt: original.salt),
        floorParameters(),
    ]
    for parameters in modified {
        #expect(throws: CryptoError.openFailed) { try vault.open(parameters: parameters) }
    }
    #expect(throws: CryptoError.openFailed) { try vault.open(vaultID: UUID()) }
    #expect(throws: CryptoError.openFailed) { try vault.open(formatVersion: 0) }
}

@Test func newerFormatVersionIsRefused() throws {
    let vault = try Vault()
    #expect(throws: CryptoError.unsupportedVersion) {
        try vault.open(formatVersion: VoltCrypto.formatVersion + 1)
    }
}

@Test func changingThePasswordKeepsTheVaultKey() throws {
    let vault = try Vault()
    let password = SecretBytes.random(count: 20)
    let parameters = floorParameters()
    let keys = try KeyHierarchy.deriveMasterKeys(password: password, parameters: parameters)
    let rewrapped = try KeyHierarchy.wrap(
        vaultKey: vault.open(), with: keys, vaultID: vault.vaultID, parameters: parameters)

    let opened = try KeyHierarchy.unwrapVaultKey(
        rewrapped, with: keys, vaultID: vault.vaultID,
        formatVersion: VoltCrypto.formatVersion, parameters: parameters)

    #expect(try opened.isEqual(to: vault.vaultKey))
}

@Test func theKEKIsWipedOnceSubkeysExist() throws {
    let kek = SecretBytes.random(count: 32)
    let keys = try KeyHierarchy.masterKeys(consuming: kek)
    #expect(kek.isWiped && kek.isZeroFilled)

    keys.wipe()
    #expect(keys.wrappingKey.isZeroFilled && keys.authenticationKey.isZeroFilled)
}

@Test func recoveryKeyOpensTheVault() throws {
    let vaultID = UUID()
    let vaultKey = KeyHierarchy.generateVaultKey()
    let recovery = RecoveryKey.generate()
    let wrapped = try KeyHierarchy.wrap(vaultKey: vaultKey, with: recovery, vaultID: vaultID)

    let typed = try RecoveryKey(parsing: recovery.formatted())
    let opened = try KeyHierarchy.unwrapVaultKey(
        wrapped, with: typed, vaultID: vaultID, formatVersion: VoltCrypto.formatVersion)

    #expect(try opened.isEqual(to: vaultKey))
    #expect(throws: CryptoError.openFailed) {
        try KeyHierarchy.unwrapVaultKey(
            wrapped, with: .generate(), vaultID: vaultID,
            formatVersion: VoltCrypto.formatVersion)
    }
}
