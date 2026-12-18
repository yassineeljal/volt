import Foundation
import Testing

@testable import VoltCrypto
@testable import VoltVault

@Test func createLockUnlockKeepsItems() async throws {
    let store = MemoryStore()
    let (session, _) = try await newVault(store)
    let id = try await session.add(sample)
    await session.lock()
    #expect(await !session.isUnlocked)
    await #expect(throws: VaultError.locked) { try await session.item(id: id) }
    await #expect(throws: VaultError.locked) { try await session.add(sample) }

    let reopened = VaultSession(store: store)
    try await reopened.unlock(password: password(master))
    #expect(try await reopened.item(id: id) == sample)
}

@Test func createRefusesToOverwrite() async throws {
    let (session, _) = try await newVault()
    await #expect(throws: VaultError.alreadyExists) {
        try await session.create(password: password("other"), parameters: fastParameters)
    }
}

@Test func unlockFailures() async throws {
    let empty = VaultSession(store: MemoryStore())
    await #expect(throws: VaultError.noVault) {
        try await empty.unlock(password: password(master))
    }

    let store = MemoryStore()
    let (session, _) = try await newVault(store)
    await session.lock()
    await #expect(throws: CryptoError.openFailed) {
        try await session.unlock(password: password("wrong"))
    }

    var meta = try #require(store.meta())
    meta.formatVersion = 2
    try store.write(meta: meta, items: [])
    await #expect(throws: CryptoError.unsupportedVersion) {
        try await session.unlock(password: password(master))
    }
    #expect(await !session.isUnlocked)
}

@Test func changedKDFParametersDoNotUnlock() async throws {
    let store = MemoryStore()
    let (session, _) = try await newVault(store)
    var meta = try #require(store.meta())
    meta.parameters = KDFParameters(
        memoryKiB: meta.parameters.memoryKiB, iterations: meta.parameters.iterations + 1,
        salt: meta.parameters.salt)
    try store.write(meta: meta, items: [])
    await #expect(throws: CryptoError.openFailed) {
        try await session.unlock(password: password(master))
    }
}

@Test func updateAndDeleteBumpTheRevision() async throws {
    let store = MemoryStore()
    let (session, _) = try await newVault(store)
    let id = try await session.add(sample)
    var changed = sample
    changed.name = "new"
    try await session.update(id: id, with: changed)
    #expect(store.item(id: id)?.revision == 2)
    #expect(try await session.item(id: id) == changed)

    try await session.delete(id: id)
    let tombstone = try #require(store.item(id: id))
    #expect(tombstone.isDeleted && tombstone.isDirty && tombstone.revision == 3)
    #expect(try await session.contents() == .init(entries: [], corrupted: []))
    await #expect(throws: VaultError.itemNotFound) { try await session.item(id: id) }
    await #expect(throws: VaultError.itemNotFound) {
        try await session.update(id: id, with: sample)
    }
}

@Test func tamperedMovedOrReplayedItemsAreReported() async throws {
    let store = MemoryStore()
    let (session, _) = try await newVault(store)
    let first = try await session.add(sample)
    let second = try await session.add(Item(name: "Other"))
    let original = try #require(store.item(id: first))

    var tamperings: [StoredItem] = []
    for index in [0, 1, original.blob.count / 2, original.blob.count - 1] {
        var copy = original
        copy.blob[index] ^= 0x01
        tamperings.append(copy)
    }
    var moved = original
    moved.blob = try #require(store.item(id: second)).blob
    var renumbered = original
    renumbered.revision += 1
    var emptied = original
    emptied.blob = Data()

    for tampered in tamperings + [moved, renumbered, emptied] {
        try store.write(meta: nil, items: [tampered])
        await #expect(throws: VaultError.corruptedItem(first)) {
            try await session.item(id: first)
        }
        let contents = try await session.contents()
        #expect(contents.corrupted == [first])
        #expect(contents.entries.map(\.id) == [second])
    }

    try await session.delete(id: first)
    #expect(try await session.contents().corrupted.isEmpty)
}

@Test func changePasswordKeepsItemsAndRecoveryKey() async throws {
    let store = MemoryStore()
    let (session, recovery) = try await newVault(store)
    let id = try await session.add(sample)
    let blob = store.item(id: id)?.blob
    let salt = store.meta()?.parameters.salt

    await #expect(throws: CryptoError.openFailed) {
        try await session.changePassword(
            current: password("wrong"), new: password("next"), parameters: fastParameters)
    }
    try await session.changePassword(
        current: password(master), new: password("next"), parameters: fastParameters)
    #expect(store.item(id: id)?.blob == blob)
    #expect(store.meta()?.parameters.salt != salt)

    await session.lock()
    await #expect(throws: CryptoError.openFailed) {
        try await session.unlock(password: password(master))
    }
    try await session.unlock(password: password("next"))
    await session.lock()
    try await session.unlock(recoveryKey: recovery)
    #expect(try await session.item(id: id) == sample)
}

@Test func resetPasswordWithTheRecoveryKey() async throws {
    let (session, recovery) = try await newVault()
    let id = try await session.add(sample)
    await session.lock()
    try await session.resetPassword(
        recoveryKey: recovery, new: password("next"), parameters: fastParameters)
    try await session.unlock(password: password("next"))
    #expect(try await session.item(id: id) == sample)
}

@Test func rekeyReencryptsEverythingAndRenewsTheRecoveryKey() async throws {
    let store = MemoryStore()
    let (session, oldRecovery) = try await newVault(store)
    let kept = try await session.add(sample)
    let deleted = try await session.add(Item(name: "Gone"))
    try await session.delete(id: deleted)
    let oldBlob = store.item(id: kept)?.blob

    let newRecovery = try await session.rekey(
        password: password(master), parameters: fastParameters)
    #expect(store.item(id: kept)?.blob != oldBlob)
    #expect(store.item(id: kept)?.revision == 2)
    #expect(store.item(id: deleted)?.revision == 3)

    await session.lock()
    await #expect(throws: CryptoError.openFailed) {
        try await session.unlock(recoveryKey: oldRecovery)
    }
    try await session.unlock(recoveryKey: newRecovery)
    #expect(try await session.item(id: kept) == sample)
    try await session.unlock(password: password(master))
    #expect(try await session.item(id: kept) == sample)
}

@Test func interruptedRekeyLeavesTheVaultUsable() async throws {
    let store = MemoryStore()
    let (session, recovery) = try await newVault(store)
    let id = try await session.add(sample)
    store.failsWrites = true
    await #expect(throws: MemoryStore.WriteFailure.self) {
        try await session.rekey(password: password(master), parameters: fastParameters)
    }
    store.failsWrites = false
    #expect(try await session.item(id: id) == sample)
    await session.lock()
    try await session.unlock(recoveryKey: recovery)
    #expect(try await session.item(id: id) == sample)
}

@Test func deletionIsAuthenticated() async throws {
    let store = MemoryStore()
    let (session, _) = try await newVault(store)
    let id = try await session.add(sample)

    // A flag flipped without the key leaves a tombstone that rekey does not vouch for.
    var forged = try #require(store.item(id: id))
    forged.isDeleted = true
    try store.write(meta: nil, items: [forged])
    _ = try await session.rekey(password: password(master), parameters: fastParameters)
    #expect(store.item(id: id) == forged)
}

@Test func aDamagedItemCanBeDeletedWithAnAuthenticTombstone() async throws {
    let store = MemoryStore()
    let (session, _) = try await newVault(store)
    let id = try await session.add(sample)
    var damaged = try #require(store.item(id: id))
    damaged.blob[5] ^= 0x01
    try store.write(meta: nil, items: [damaged])

    try await session.delete(id: id)
    _ = try await session.rekey(password: password(master), parameters: fastParameters)
    // Rekey keeps only the tombstones that authenticate.
    #expect(store.item(id: id)?.revision == 3)
}

@Test func rekeyStopsOnADamagedItem() async throws {
    let store = MemoryStore()
    let (session, _) = try await newVault(store)
    let id = try await session.add(sample)
    var damaged = try #require(store.item(id: id))
    damaged.blob[5] ^= 0x01
    try store.write(meta: nil, items: [damaged])
    let meta = store.meta()

    await #expect(throws: VaultError.corruptedItem(id)) {
        try await session.rekey(password: password(master), parameters: fastParameters)
    }
    #expect(store.meta() == meta)

    try await session.delete(id: id)
    _ = try await session.rekey(password: password(master), parameters: fastParameters)
}

@Test func searchAndTags() async throws {
    let (session, _) = try await newVault()
    try await session.add(sample)
    try await session.add(Item(type: .note, name: "Éphémère", tags: ["Perso"]))

    #expect(try await session.search("").map(\.item.name) == ["Éphémère", "GitHub"])
    #expect(try await session.search("ephe").map(\.item.name) == ["Éphémère"])
    #expect(try await session.search("ALICE").map(\.item.name) == ["GitHub"])
    #expect(try await session.search("github.com").map(\.item.name) == ["GitHub"])
    #expect(try await session.search("", tag: "perso").map(\.item.name) == ["Éphémère"])
    #expect(try await session.search("git", tag: "perso").isEmpty)
    #expect(try await session.search("s3cret").isEmpty)
    #expect(try await session.tags() == ["dev", "Perso"])
}

@Test func secretsDoNotLeakIntoStorageOrDescriptions() async throws {
    let store = MemoryStore()
    let (session, _) = try await newVault(store)
    let id = try await session.add(sample)
    let blob = try #require(store.item(id: id)).blob
    #expect(blob.range(of: Data("s3cret-sentinel".utf8)) == nil)
    #expect(blob.range(of: Data("GitHub".utf8)) == nil)

    var dumped = ""
    dump(try await session.contents(), to: &dumped)
    #expect(!dumped.contains("sentinel"))
    #expect(!"\(sample)".contains("sentinel"))
}

@Test func replacedAndLockedKeysAreZeroed() async throws {
    let (session, _) = try await newVault()
    var previous = await session.keyBuffers
    #expect(previous.map { $0.isZeroFilled } == [false, false])

    try await session.unlock(password: password(master))
    #expect(previous.map { $0.isZeroFilled } == [true, true])

    previous = await session.keyBuffers
    _ = try await session.rekey(password: password(master), parameters: fastParameters)
    #expect(previous.map { $0.isZeroFilled } == [true, true])

    previous = await session.keyBuffers
    #expect(previous.map { $0.isZeroFilled } == [false, false])
    await session.lock()
    #expect(previous.map { $0.isZeroFilled } == [true, true])
}

@Test func rekeyReplacesTheBiometricKey() async throws {
    let store = MemoryStore()
    let biometrics = MemoryBiometrics()
    let session = VaultSession(store: store, biometrics: biometrics)
    _ = try await session.create(password: password(master), parameters: fastParameters)
    let id = try await session.add(sample)
    try await session.enableBiometricUnlock()
    let old = biometrics.saved

    _ = try await session.rekey(password: password(master), parameters: fastParameters)
    #expect(biometrics.saved != old)
    await session.lock()
    try await session.unlockWithBiometrics(reason: "test")
    #expect(try await session.item(id: id) == sample)
}

@Test func lockingDuringTheBiometricPromptWins() async throws {
    let biometrics = MemoryBiometrics()
    let session = VaultSession(store: MemoryStore(), biometrics: biometrics)
    _ = try await session.create(password: password(master), parameters: fastParameters)
    try await session.enableBiometricUnlock()
    await session.lock()
    biometrics.duringPrompt = { await session.lock() }

    await #expect(throws: BiometricError.cancelled) {
        try await session.unlockWithBiometrics(reason: "test")
    }
    #expect(await !session.isUnlocked)
}

@Test func lockPolicyAsksForThePasswordAgain() {
    let now = Date()
    let last = LockPolicy.PasswordUnlock(date: now, bootID: "a")
    #expect(!LockPolicy.requiresPassword(last: last, bootID: "a", now: now + 60))
    #expect(LockPolicy.requiresPassword(last: nil, bootID: "a", now: now))
    #expect(LockPolicy.requiresPassword(last: last, bootID: "b", now: now))
    #expect(LockPolicy.requiresPassword(last: last, bootID: "", now: now))
    #expect(LockPolicy.requiresPassword(last: last, bootID: "a", now: now - 60))
    #expect(
        LockPolicy.requiresPassword(
            last: last, bootID: "a", now: now + LockPolicy.maximumPasswordAge + 1))
    #expect(!LockPolicy.currentBootID().isEmpty)
}
