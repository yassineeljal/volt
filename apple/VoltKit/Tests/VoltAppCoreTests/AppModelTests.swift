import Foundation
import Testing
import VoltCrypto
import VoltVault

@testable import VoltAppCore

private final class FakeBiometrics: BiometricKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [UUID: Data] = [:]

    func hasKey(vaultID: UUID) -> Bool {
        lock.withLock { keys[vaultID] != nil }
    }

    func save(_ key: SecretBytes, vaultID: UUID) throws {
        let data = try key.withUnsafeBytes { Data($0) }
        lock.withLock { keys[vaultID] = data }
    }

    func load(vaultID: UUID, reason: String) async throws -> SecretBytes {
        guard let data = lock.withLock({ keys[vaultID] }) else { throw BiometricError.notAvailable }
        return SecretBytes(copying: data)
    }

    func delete(vaultID: UUID) throws {
        lock.withLock { keys[vaultID] = nil }
    }
}

/// A model on an in-memory vault, with a clock and a boot identifier that tests can move.
@MainActor
private final class Harness {
    let store: SwiftDataStore
    let biometrics = FakeBiometrics()
    let suite = "volt-tests-\(UUID().uuidString)"
    var date = Date()
    var instant = ContinuousClock().now
    let staging = URL.temporaryDirectory.appending(path: "volt-staging-\(UUID().uuidString)")

    init() throws {
        store = try SwiftDataStore.inMemory()
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    /// A new model on the same storage, as after relaunching the app.
    func launch(bootID: String = "boot-1") async throws -> AppModel {
        let environment = AppModel.Environment(
            defaults: try #require(UserDefaults(suiteName: suite)),
            bootID: bootID,
            now: { self.date },
            instant: { self.instant },
            newParameters: {
                KDFParameters(
                    memoryKiB: KDFParameters.minimumMemoryKiB,
                    iterations: KDFParameters.minimumIterations)
            },
            stagingDirectory: staging)
        let session = VaultSession(store: store, biometrics: biometrics)
        let model = AppModel(session: session, environment: environment)
        await model.start()
        return model
    }

    /// Creates the vault and confirms the recovery key.
    func unlockedModel() async throws -> AppModel {
        let model = try await launch()
        await model.createVault(password: master, confirmation: master)
        let key = try recoveryKey(of: model)
        #expect(await model.confirmRecoveryKey(lastGroups: String(key.suffix(9))))
        return model
    }
}

private let master = "correct horse battery staple"

@MainActor
private func recoveryKey(of model: AppModel) throws -> String {
    guard case .recovery(let key) = model.screen else {
        Issue.record("no recovery key on screen: \(model.screen)")
        throw CancellationError()
    }
    return key
}

private func draft(_ name: String) -> ItemDraft {
    var draft = ItemDraft()
    draft.name = name
    return draft
}

@MainActor @Test func onboardingChecksThePassword() async throws {
    let harness = try Harness()
    let model = try await harness.launch()
    #expect(model.screen == .onboarding)
    await model.createVault(password: "short", confirmation: "short")
    #expect(model.failure == .weakPassword)
    await model.createVault(password: master, confirmation: master + "x")
    #expect(model.failure == .passwordMismatch)
    #expect(model.screen == .onboarding)
}

@MainActor @Test func theRecoveryKeyMustBeTypedBack() async throws {
    let harness = try Harness()
    let model = try await harness.launch()
    await model.createVault(password: master, confirmation: master)
    let key = try recoveryKey(of: model)
    #expect(await !model.confirmRecoveryKey(lastGroups: "0000-0000"))
    #expect(await !model.confirmRecoveryKey(lastGroups: ""))
    #expect(await model.confirmRecoveryKey(lastGroups: key.suffix(9).lowercased()))
    #expect(model.screen == .unlocked)
}

@MainActor @Test func anUnconfirmedRecoveryKeyIsReplaced() async throws {
    let harness = try Harness()
    let first = try await harness.launch()
    await first.createVault(password: master, confirmation: master)
    let lost = try recoveryKey(of: first)

    let second = try await harness.launch()
    #expect(second.screen == .locked)
    await second.unlock(password: master)
    #expect(try recoveryKey(of: second) != lost)
}

@MainActor @Test func addEditSearchDeleteAndLock() async throws {
    let harness = try Harness()
    let model = try await harness.unlockedModel()
    var first = draft("GitHub")
    first.tags = "dev, work"
    await model.save(first, id: nil)
    await model.save(draft("Bank"), id: nil)
    await model.save(draft("  "), id: nil)
    #expect(model.entries.map(\.item.name) == ["Bank", "GitHub"])
    #expect(model.tags == ["dev", "work"])

    model.query = "git"
    let entry = try #require(model.visibleEntries.first)
    var edited = ItemDraft(entry.item)
    edited.name = "GitHub 2"
    await model.save(edited, id: entry.id)
    #expect(model.visibleEntries.map(\.item.name) == ["GitHub 2"])

    await model.delete(id: entry.id)
    #expect(model.entries.map(\.item.name) == ["Bank"])

    await model.lock()
    #expect(model.screen == .locked)
    #expect(model.entries.isEmpty && model.query.isEmpty)
    await model.unlock(password: "wrong password")
    #expect(model.failure == .wrongPassword)
    await model.unlock(password: master)
    #expect(model.entries.map(\.item.name) == ["Bank"])
}

@MainActor @Test func locksAfterTheDelayInTheBackground() async throws {
    let harness = try Harness()
    let model = try await harness.unlockedModel()

    await model.enteredBackground()
    harness.instant += .seconds(30)
    await model.becameActive()
    #expect(model.screen == .unlocked)

    await model.enteredBackground()
    harness.instant += .seconds(61)
    await model.becameActive()
    #expect(model.screen == .locked)

    await model.unlock(password: master)
    model.autoLockSeconds = 0
    await model.enteredBackground()
    #expect(model.screen == .locked)
}

@MainActor @Test func biometricsNeedARecentPassword() async throws {
    let harness = try Harness()
    let model = try await harness.unlockedModel()
    await model.setBiometricUnlock(true)
    #expect(model.isBiometricUnlockEnabled)
    await model.lock()
    #expect(model.canUseBiometrics)
    await model.unlockWithBiometrics(reason: "test")
    #expect(model.screen == .unlocked)

    let rebooted = try await harness.launch(bootID: "boot-2")
    #expect(!rebooted.canUseBiometrics)

    harness.date += LockPolicy.maximumPasswordAge + 1
    let later = try await harness.launch()
    #expect(!later.canUseBiometrics)
    await later.unlockWithBiometrics(reason: "test")
    #expect(later.screen == .locked)

    await later.unlock(password: master)
    await later.setBiometricUnlock(false)
    await later.lock()
    #expect(!later.canUseBiometrics)
}

@Test func draftsKeepTheFieldsTheyDoNotShow() {
    let item = Item(
        name: "A", username: "u", password: "p", urls: ["https://a.example"], totp: "otpauth://x",
        custom: [.init(key: "k", value: "v")],
        passwordHistory: [.init(value: "old", changedAt: 1)], createdAt: 5)
    #expect(ItemDraft(item).item() == item)

    var note = ItemDraft(item)
    note.type = .note
    #expect(note.item().password == nil && note.item().urls.isEmpty)
    #expect(note.item().totp == nil)
}

@MainActor @Test func changesTheMasterPassword() async throws {
    let harness = try Harness()
    let model = try await harness.unlockedModel()
    await model.setBiometricUnlock(true)
    let next = "another long passphrase"

    #expect(await !model.changePassword(current: master, new: "short", confirmation: "short"))
    #expect(model.failure == .weakPassword)
    #expect(await !model.changePassword(current: master, new: next, confirmation: next + "!"))
    #expect(model.failure == .passwordMismatch)
    #expect(await !model.changePassword(current: "wrong", new: next, confirmation: next))
    #expect(model.failure == .wrongPassword)
    #expect(await model.changePassword(current: master, new: next, confirmation: next))

    await model.lock()
    #expect(model.canUseBiometrics)
    await model.unlock(password: master)
    #expect(model.failure == .wrongPassword)
    await model.unlock(password: next)
    #expect(model.screen == .unlocked)
}

@MainActor @Test func exportsAndImportsBack() async throws {
    let harness = try Harness()
    let model = try await harness.unlockedModel()
    await model.save(draft("GitHub"), id: nil)
    let key = "export passphrase 1"

    #expect(await model.export(masterPassword: "no", exportPassword: nil, confirmation: "") == nil)
    #expect(model.failure == .wrongPassword)
    #expect(
        await model.export(masterPassword: master, exportPassword: "weak", confirmation: "weak")
            == nil)
    #expect(model.failure == .weakPassword)

    let export = try #require(
        await model.export(masterPassword: master, exportPassword: key, confirmation: key))
    #expect(await model.importItems(from: export.file) == .passwordRequired)
    #expect(model.failure == nil)
    #expect(await model.importItems(from: export.file, password: "not it") == nil)
    #expect(model.failure == .wrongPassword)
    #expect(
        await model.importItems(from: export.file, password: key)
            == .imported(.init(added: 1, skipped: 0)))
    #expect(model.entries.map(\.item.name) == ["GitHub", "GitHub"])

    #expect(await model.importItems(from: Data("nonsense".utf8)) == nil)
    #expect(model.failure == .importUnrecognized)
}

@MainActor @Test func readsAnImportFileWithinTheSizeLimit() async throws {
    let harness = try Harness()
    let model = try await harness.unlockedModel()
    let url = URL.temporaryDirectory.appending(path: "volt-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: url) }

    try Data("hello".utf8).write(to: url)
    #expect(await model.readImportFile(at: url) == Data("hello".utf8))
    try Data(count: 11 * 1024 * 1024).write(to: url)
    #expect(await model.readImportFile(at: url) == nil)
    #expect(model.failure == .importTooLarge)
}

@Test func draftsRefuseAnUnreadableOneTimeCode() {
    var draft = ItemDraft()
    draft.name = "Site"
    draft.totp = "not a secret!"
    #expect(!draft.isValid)
    draft.totp = " GEZDGNBV "
    #expect(draft.isValid)
    #expect(draft.item().totp == "GEZDGNBV")
    draft.type = .note
    #expect(draft.item().totp == nil)

    // An imported value that Volt cannot read is kept while other fields change.
    var imported = ItemDraft(Item(name: "Steam", totp: "steam://GEZDGNBV"))
    imported.name = "Steam account"
    #expect(imported.isValid)
    #expect(imported.item().totp == "steam://GEZDGNBV")
}

@MainActor @Test func aStagedExportDoesNotOutliveItsUse() async throws {
    let harness = try Harness()
    let model = try await harness.unlockedModel()

    let url = try #require(model.stageExport(Data("secret".utf8)))
    #expect(try Data(contentsOf: url) == Data("secret".utf8))
    model.discardStagedExport()
    #expect(!FileManager.default.fileExists(atPath: url.path))

    #expect(model.stageExport(Data("secret".utf8)) == url)
    await model.lock()
    #expect(!FileManager.default.fileExists(atPath: url.path))

    // As after being killed with the panel open.
    #expect(model.stageExport(Data("secret".utf8)) == url)
    _ = try await harness.launch()
    #expect(!FileManager.default.fileExists(atPath: url.path))
}
