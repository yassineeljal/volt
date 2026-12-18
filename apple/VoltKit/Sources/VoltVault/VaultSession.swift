import Foundation
import VoltCrypto

/// The only owner of the unlocked keys.
public actor VaultSession {
    public struct Entry: Equatable, Sendable {
        public let id: UUID
        public let item: Item
    }

    public struct Contents: Equatable, Sendable {
        /// Sorted by name.
        public let entries: [Entry]
        /// Items that do not decrypt: tampered with or damaged.
        public let corrupted: [UUID]
    }

    private struct Keys {
        let vaultID: UUID
        let vaultKey: SecretBytes
        let itemKey: SecretBytes

        init(vaultID: UUID, vaultKey: SecretBytes) throws {
            self.vaultID = vaultID
            self.vaultKey = vaultKey
            itemKey = try Subkey.itemEncryption.derive(from: vaultKey)
        }

        func wipe() {
            vaultKey.wipe()
            itemKey.wipe()
        }

        func seal(_ item: Item, id: UUID, revision: UInt64) throws -> Data {
            let content = try ItemCoding.encode(item)
            defer { content.wipe() }
            return try ItemCipher.seal(
                content, itemKey: itemKey,
                context: ItemContext(vaultID: vaultID, itemID: id, revision: revision))
        }

        func open(_ stored: StoredItem) throws -> Item {
            do {
                let context = ItemContext(
                    vaultID: vaultID, itemID: stored.id, revision: stored.revision)
                let content = try ItemCipher.open(
                    stored.blob, itemKey: itemKey, context: context)
                defer { content.wipe() }
                return try ItemCoding.decode(content)
            } catch {
                // Decoding errors can quote the content, so none of them leaves this function.
                throw VaultError.corruptedItem(stored.id)
            }
        }
    }

    private let store: any Store
    private var keys: Keys?

    public init(store: any Store) {
        self.store = store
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
        let newKeys = try Keys(vaultID: vaultID, vaultKey: vaultKey)
        try store.write(meta: meta, items: [])
        replaceKeys(with: newKeys)
        return recoveryKey
    }

    public func unlock(password: SecretBytes) throws {
        let meta = try requireMeta()
        let vaultKey = try unwrap(meta, password: password)
        replaceKeys(with: try Keys(vaultID: meta.vaultID, vaultKey: vaultKey))
    }

    public func unlock(recoveryKey: RecoveryKey) throws {
        let meta = try requireMeta()
        let vaultKey = try unwrap(meta, recoveryKey: recoveryKey)
        replaceKeys(with: try Keys(vaultID: meta.vaultID, vaultKey: vaultKey))
    }

    /// Wipes the keys.
    public func lock() {
        replaceKeys(with: nil)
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
        let newKeys = try Keys(vaultID: meta.vaultID, vaultKey: vaultKey)
        let recoveryKey = RecoveryKey.generate()
        let wrapped = try wrap(
            vaultKey, password: password, parameters: parameters, id: meta.vaultID)
        meta.formatVersion = VoltCrypto.formatVersion
        meta.parameters = wrapped.parameters
        meta.wrappedVaultKey = wrapped.data
        meta.wrappedVaultKeyRecovery = try KeyHierarchy.wrap(
            vaultKey: vaultKey, with: recoveryKey, vaultID: meta.vaultID)

        let items = try store.items().compactMap { stored -> StoredItem? in
            let item: Item
            do {
                item = try oldKeys.open(stored)
            } catch  where stored.isDeleted {
                return nil
            }
            var next = stored
            next.revision += 1
            next.blob = try newKeys.seal(item, id: next.id, revision: next.revision)
            next.isDirty = true
            return next
        }
        try store.write(meta: meta, items: items)
        replaceKeys(with: newKeys)
        return recoveryKey
    }

    // MARK: - Items

    @discardableResult
    public func add(_ item: Item) throws -> UUID {
        let keys = try requireKeys()
        let id = UUID()
        let stored = StoredItem(
            id: id, revision: 1, serverRevision: nil,
            blob: try keys.seal(item, id: id, revision: 1),
            updatedAt: Date(), isDeleted: false, isDirty: true)
        try store.write(meta: nil, items: [stored])
        return id
    }

    public func item(id: UUID) throws -> Item {
        let keys = try requireKeys()
        return try keys.open(requireLiveItem(id))
    }

    public func update(id: UUID, with item: Item) throws {
        let keys = try requireKeys()
        var stored = try requireLiveItem(id)
        stored.revision += 1
        stored.blob = try keys.seal(item, id: id, revision: stored.revision)
        stored.updatedAt = Date()
        stored.isDirty = true
        try store.write(meta: nil, items: [stored])
    }

    /// Soft delete: the item stays as a tombstone.
    public func delete(id: UUID) throws {
        let keys = try requireKeys()
        var stored = try requireLiveItem(id)
        // A damaged item can still be deleted; its blob is left as it is.
        let item = try? keys.open(stored)
        stored.revision += 1
        if let item {
            stored.blob = try keys.seal(item, id: id, revision: stored.revision)
        }
        stored.updatedAt = Date()
        stored.isDeleted = true
        stored.isDirty = true
        try store.write(meta: nil, items: [stored])
    }

    public func contents() throws -> Contents {
        let keys = try requireKeys()
        var entries: [Entry] = []
        var corrupted: [UUID] = []
        for stored in try store.items() where !stored.isDeleted {
            do {
                entries.append(Entry(id: stored.id, item: try keys.open(stored)))
            } catch {
                corrupted.append(stored.id)
            }
        }
        entries.sort { $0.item.name.localizedStandardCompare($1.item.name) == .orderedAscending }
        return Contents(entries: entries, corrupted: corrupted)
    }

    /// Entries whose name, username, URL or tag contains `query`, ignoring case and accents.
    /// With `tag`, only entries carrying it. Runs in memory: no index is stored.
    public func search(_ query: String, tag: String? = nil) throws -> [Entry] {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return try contents().entries.filter { entry in
            let item = entry.item
            if let tag,
                !item.tags.contains(where: { $0.compare(tag, options: options) == .orderedSame })
            {
                return false
            }
            let fields = [item.name, item.username ?? ""] + item.urls + item.tags
            return query.isEmpty || fields.contains { $0.range(of: query, options: options) != nil }
        }
    }

    /// Tags in use, sorted.
    public func tags() throws -> [String] {
        let all = try contents().entries.flatMap(\.item.tags)
        return Set(all).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    // MARK: - Helpers

    private func replaceKeys(with newKeys: Keys?) {
        keys?.wipe()
        keys = newKeys
    }

    private func requireKeys() throws -> Keys {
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
