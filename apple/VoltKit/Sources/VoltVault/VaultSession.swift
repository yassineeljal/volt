import Foundation
import VoltCrypto

/// The only owner of the unlocked keys.
public actor VaultSession {
    let store: any Store
    private let biometrics: (any BiometricKeyStore)?
    private var keys: SessionKeys?
    /// Changes on every lock, so that a biometric prompt answered afterwards does not unlock.
    private var lockCount = 0

    public init(store: any Store, biometrics: (any BiometricKeyStore)? = nil) {
        self.store = store
        self.biometrics = biometrics
    }

    public var isUnlocked: Bool { keys != nil }

    /// For tests only: the live key buffers, to check by inspection that they get wiped.
    var keyBuffers: [SecretBytes] { keys.map { [$0.vaultKey, $0.itemKey] } ?? [] }

    // MARK: - Lifecycle

    /// Creates the vault and leaves it unlocked. Show the returned recovery key once.
    public func create(password: SecretBytes, parameters: KDFParameters) throws -> RecoveryKey {
        guard try store.meta() == nil else { throw VaultError.alreadyExists }
        let vaultID = UUID()
        let vaultKey = KeyHierarchy.generateVaultKey()
        let recoveryKey = RecoveryKey.generate()
        let wrapped = try wrap(vaultKey, password: password, parameters: parameters, id: vaultID)
        let meta = VaultMeta(
            formatVersion: VoltCrypto.formatVersion,
            vaultID: vaultID,
            createdAt: Date(),
            parameters: wrapped.parameters,
            wrappedVaultKey: wrapped.data,
            wrappedVaultKeyRecovery: try KeyHierarchy.wrap(
                vaultKey: vaultKey, with: recoveryKey, vaultID: vaultID),
            deviceID: UUID())
        let newKeys = try SessionKeys(vaultID: vaultID, vaultKey: vaultKey)
        try store.write(meta: meta, items: [])
        replaceKeys(with: newKeys)
        return recoveryKey
    }

    public func unlock(password: SecretBytes) throws {
        let meta = try requireMeta()
        let vaultKey = try unwrap(meta, password: password)
        replaceKeys(with: try SessionKeys(vaultID: meta.vaultID, vaultKey: vaultKey))
    }

    public func unlock(recoveryKey: RecoveryKey) throws {
        let meta = try requireMeta()
        let vaultKey = try unwrap(meta, recoveryKey: recoveryKey)
        replaceKeys(with: try SessionKeys(vaultID: meta.vaultID, vaultKey: vaultKey))
    }

    /// Wipes the keys.
    public func lock() {
        lockCount += 1
        replaceKeys(with: nil)
    }

    public func hasVault() throws -> Bool {
        try store.meta() != nil
    }

    // MARK: - Biometrics

    public func isBiometricUnlockEnabled() throws -> Bool {
        guard let biometrics, let meta = try store.meta() else { return false }
        return biometrics.hasKey(vaultID: meta.vaultID)
    }

    public func enableBiometricUnlock() throws {
        let keys = try requireKeys()
        guard let biometrics else { throw BiometricError.notAvailable }
        try biometrics.save(keys.vaultKey, vaultID: keys.vaultID)
    }

    public func disableBiometricUnlock() throws {
        try biometrics?.delete(vaultID: requireMeta().vaultID)
    }

    public func unlockWithBiometrics(reason: String) async throws {
        let meta = try requireMeta()
        guard let biometrics else { throw BiometricError.notAvailable }
        let before = lockCount
        let vaultKey = try await biometrics.load(vaultID: meta.vaultID, reason: reason)
        guard lockCount == before else {
            vaultKey.wipe()
            throw BiometricError.cancelled
        }
        replaceKeys(with: try SessionKeys(vaultID: meta.vaultID, vaultKey: vaultKey))
    }

    /// Replaces the recovery key, for one that was never written down. The old one stops working.
    public func renewRecoveryKey() throws -> RecoveryKey {
        let keys = try requireKeys()
        var meta = try requireMeta()
        let recoveryKey = RecoveryKey.generate()
        meta.wrappedVaultKeyRecovery = try KeyHierarchy.wrap(
            vaultKey: keys.vaultKey, with: recoveryKey, vaultID: meta.vaultID)
        try store.write(meta: meta, items: [])
        return recoveryKey
    }

    // MARK: - Password and keys

    /// Wraps the same vault key again. Items and the recovery key stay valid.
    public func changePassword(
        current: SecretBytes, new: SecretBytes, parameters: KDFParameters
    ) throws {
        let meta = try requireMeta()
        let vaultKey = try unwrap(meta, password: current)
        defer { vaultKey.wipe() }
        try rewrap(vaultKey, in: meta, password: new, parameters: parameters)
    }

    /// Throws if this is not the master password. Asked again before sensitive operations.
    public func verifyPassword(_ password: SecretBytes) throws {
        try unwrap(requireMeta(), password: password).wipe()
    }

    /// For a forgotten password.
    public func resetPassword(
        recoveryKey: RecoveryKey, new: SecretBytes, parameters: KDFParameters
    ) throws {
        let meta = try requireMeta()
        let vaultKey = try unwrap(meta, recoveryKey: recoveryKey)
        defer { vaultKey.wipe() }
        try rewrap(vaultKey, in: meta, password: new, parameters: parameters)
    }

    /// Replaces the vault key and encrypts every item again, in one write.
    ///
    /// The old recovery key stops working: show the returned one. A damaged live item aborts the
    /// operation; delete it first.
    public func rekey(password: SecretBytes, parameters: KDFParameters) throws -> RecoveryKey {
        let oldKeys = try requireKeys()
        var meta = try requireMeta()
        try unwrap(meta, password: password).wipe()

        let vaultKey = KeyHierarchy.generateVaultKey()
        let newKeys = try SessionKeys(vaultID: meta.vaultID, vaultKey: vaultKey)
        let recoveryKey = RecoveryKey.generate()
        let wrapped = try wrap(
            vaultKey, password: password, parameters: parameters, id: meta.vaultID)
        meta.formatVersion = VoltCrypto.formatVersion
        meta.parameters = wrapped.parameters
        meta.wrappedVaultKey = wrapped.data
        meta.wrappedVaultKeyRecovery = try KeyHierarchy.wrap(
            vaultKey: vaultKey, with: recoveryKey, vaultID: meta.vaultID)

        let items = try store.items().compactMap { stored -> StoredItem? in
            var next = stored
            next.revision += 1
            if stored.isDeleted {
                // A tombstone that does not authenticate is dropped, not vouched for.
                guard let content = try? oldKeys.content(of: stored) else { return nil }
                defer { content.wipe() }
                next.blob = try newKeys.seal(
                    content, id: next.id, revision: next.revision, isDeleted: true)
            } else {
                next.blob = try newKeys.seal(
                    oldKeys.open(stored), id: next.id, revision: next.revision)
            }
            next.isDirty = true
            return next
        }
        // The stored copy of the old key is removed first: an interruption then only costs
        // biometric unlock, never leaves a stale key behind.
        let usedBiometrics = biometrics?.hasKey(vaultID: meta.vaultID) ?? false
        try biometrics?.delete(vaultID: meta.vaultID)
        try store.write(meta: meta, items: items)
        replaceKeys(with: newKeys)
        if usedBiometrics {
            // Failing here must not hide the new recovery key: the user can enable it again.
            try? biometrics?.save(vaultKey, vaultID: meta.vaultID)
        }
        return recoveryKey
    }

    // MARK: - Items

    @discardableResult
    public func add(_ item: Item) throws -> UUID {
        let keys = try requireKeys()
        let stored = try newItem(item, keys: keys)
        try store.write(meta: nil, items: [stored])
        return stored.id
    }

    /// Adds them all in one write: all or nothing.
    public func add(contentsOf items: [Item]) throws {
        let keys = try requireKeys()
        try store.write(meta: nil, items: items.map { try newItem($0, keys: keys) })
    }

    private func newItem(_ item: Item, keys: SessionKeys) throws -> StoredItem {
        let id = UUID()
        return StoredItem(
            id: id, revision: 1, serverRevision: nil,
            blob: try keys.seal(item, id: id, revision: 1),
            updatedAt: Date(), isDeleted: false, isDirty: true)
    }

    public func item(id: UUID) throws -> Item {
        let keys = try requireKeys()
        return try keys.open(requireLiveItem(id))
    }

    public func update(id: UUID, with item: Item) throws {
        let keys = try requireKeys()
        var stored = try requireLiveItem(id)
        var item = item
        let now = Date()
        // A damaged item can still be replaced; there is then no former password to keep.
        if let previous = try? keys.open(stored) {
            item.recordPasswordChange(from: previous, at: now)
        }
        stored.revision += 1
        stored.blob = try keys.seal(item, id: id, revision: stored.revision)
        stored.updatedAt = now
        stored.isDirty = true
        try store.write(meta: nil, items: [stored])
    }

    /// Soft delete: the item stays as a tombstone.
    public func delete(id: UUID) throws {
        let keys = try requireKeys()
        var stored = try requireLiveItem(id)
        // A damaged item can still be deleted: its tombstone is then sealed with no content.
        let content = (try? keys.content(of: stored)) ?? SecretBytes(count: 0) { _ in }
        defer { content.wipe() }
        stored.revision += 1
        stored.blob = try keys.seal(content, id: id, revision: stored.revision, isDeleted: true)
        stored.updatedAt = Date()
        stored.isDeleted = true
        stored.isDirty = true
        try store.write(meta: nil, items: [stored])
    }

    // MARK: - Helpers

    private func replaceKeys(with newKeys: SessionKeys?) {
        keys?.wipe()
        keys = newKeys
    }

    func requireKeys() throws -> SessionKeys {
        guard let keys else { throw VaultError.locked }
        return keys
    }

    private func requireMeta() throws -> VaultMeta {
        guard let meta = try store.meta() else { throw VaultError.noVault }
        return meta
    }

    private func requireLiveItem(_ id: UUID) throws -> StoredItem {
        guard let stored = try store.item(id: id), !stored.isDeleted else {
            throw VaultError.itemNotFound
        }
        return stored
    }

    private func unwrap(_ meta: VaultMeta, password: SecretBytes) throws -> SecretBytes {
        let masterKeys = try KeyHierarchy.deriveMasterKeys(
            password: password, parameters: meta.parameters)
        defer { masterKeys.wipe() }
        return try KeyHierarchy.unwrapVaultKey(
            meta.wrappedVaultKey, with: masterKeys, vaultID: meta.vaultID,
            formatVersion: meta.formatVersion, parameters: meta.parameters)
    }

    private func unwrap(_ meta: VaultMeta, recoveryKey: RecoveryKey) throws -> SecretBytes {
        try KeyHierarchy.unwrapVaultKey(
            meta.wrappedVaultKeyRecovery, with: recoveryKey, vaultID: meta.vaultID,
            formatVersion: meta.formatVersion)
    }

    /// Wraps with a salt that is always new.
    private func wrap(
        _ vaultKey: SecretBytes, password: SecretBytes, parameters: KDFParameters, id: UUID
    ) throws -> (data: Data, parameters: KDFParameters) {
        let salted = KDFParameters(
            algorithm: parameters.algorithm, memoryKiB: parameters.memoryKiB,
            iterations: parameters.iterations, parallelism: parameters.parallelism)
        let masterKeys = try KeyHierarchy.deriveMasterKeys(password: password, parameters: salted)
        defer { masterKeys.wipe() }
        let data = try KeyHierarchy.wrap(
            vaultKey: vaultKey, with: masterKeys, vaultID: id, parameters: salted)
        return (data, salted)
    }

    private func rewrap(
        _ vaultKey: SecretBytes, in meta: VaultMeta, password: SecretBytes,
        parameters: KDFParameters
    ) throws {
        var meta = meta
        // `KeyHierarchy.wrap` binds the current format version: a future format must migrate the
        // vault, recovery copy included, before this runs.
        let wrapped = try wrap(
            vaultKey, password: password, parameters: parameters, id: meta.vaultID)
        meta.parameters = wrapped.parameters
        meta.wrappedVaultKey = wrapped.data
        try store.write(meta: meta, items: [])
    }
}
