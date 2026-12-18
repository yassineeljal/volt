import Foundation
import SwiftData
import VoltCrypto

/// First version of the local schema. Later versions add a stage to `VaultMigrationPlan`.
enum VaultSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [MetaRecord.self, ItemRecord.self] }

    @Model
    final class MetaRecord {
        var formatVersion: Int = 0
        var vaultID: UUID = UUID()
        var createdAt: Date = Date.distantPast
        var kdfAlgorithm: Int = 0
        var kdfSalt: Data = Data()
        var kdfMemoryKiB: Int = 0
        var kdfIterations: Int = 0
        var kdfParallelism: Int = 0
        var wrappedVaultKey: Data = Data()
        var wrappedVaultKeyRecovery: Data = Data()
        var deviceID: UUID = UUID()

        init() {}
    }

    @Model
    final class ItemRecord {
        @Attribute(.unique) var id: UUID = UUID()
        var revision: Int = 0
        var serverRevision: Int?
        var blob: Data = Data()
        var updatedAt: Date = Date.distantPast
        var isTombstone: Bool = false
        var isDirty: Bool = false

        init(id: UUID) {
            self.id = id
        }
    }
}

enum VaultMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [VaultSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

/// `Store` backed by SwiftData. Each call uses its own context; each write is one save.
public struct SwiftDataStore: Store {
    private typealias MetaRecord = VaultSchemaV1.MetaRecord
    private typealias ItemRecord = VaultSchemaV1.ItemRecord

    private let container: ModelContainer

    /// Opens or creates the vault files in `directory`.
    public init(directory: URL) throws {
        try Self.prepare(directory)
        try self.init(
            configuration: ModelConfiguration(
                url: directory.appending(path: "vault.store"), cloudKitDatabase: .none))
    }

    /// Nothing is written to disk. For tests and previews.
    public static func inMemory() throws -> SwiftDataStore {
        try SwiftDataStore(configuration: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private init(configuration: ModelConfiguration) throws {
        container = try ModelContainer(
            for: Schema(versionedSchema: VaultSchemaV1.self),
            migrationPlan: VaultMigrationPlan.self,
            configurations: configuration)
    }

    /// Files are unreadable while an iOS device is locked. They stay in device backups.
    private static func prepare(_ directory: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
            // New files inherit the class of their directory; existing ones are updated.
            let existing = try manager.contentsOfDirectory(atPath: directory.path)
                .map { directory.appending(path: $0).path }
            for path in [directory.path] + existing {
                try manager.setAttributes(
                    [.protectionKey: FileProtectionType.complete], ofItemAtPath: path)
            }
        #endif
    }

    public func meta() throws -> VaultMeta? {
        guard let record = try ModelContext(container).fetch(FetchDescriptor<MetaRecord>()).first
        else { return nil }
        guard let formatVersion = UInt8(exactly: record.formatVersion),
            let rawAlgorithm = UInt8(exactly: record.kdfAlgorithm),
            let algorithm = KDFParameters.Algorithm(rawValue: rawAlgorithm),
            let memory = UInt32(exactly: record.kdfMemoryKiB),
            let iterations = UInt32(exactly: record.kdfIterations),
            let parallelism = UInt8(exactly: record.kdfParallelism)
        else { throw VaultError.corruptedStore }
        return VaultMeta(
            formatVersion: formatVersion,
            vaultID: record.vaultID,
            createdAt: record.createdAt,
            parameters: KDFParameters(
                algorithm: algorithm, memoryKiB: memory, iterations: iterations,
                parallelism: parallelism, salt: record.kdfSalt),
            wrappedVaultKey: record.wrappedVaultKey,
            wrappedVaultKeyRecovery: record.wrappedVaultKeyRecovery,
            deviceID: record.deviceID)
    }

    public func items() throws -> [StoredItem] {
        try ModelContext(container).fetch(FetchDescriptor<ItemRecord>()).map(Self.value)
    }

    public func item(id: UUID) throws -> StoredItem? {
        try record(id: id, in: ModelContext(container)).map(Self.value)
    }

    public func write(meta: VaultMeta?, items: [StoredItem]) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        if let meta {
            try update(meta, in: context)
        }
        for item in items {
            let record = try record(id: item.id, in: context) ?? ItemRecord(id: item.id)
            guard let revision = Int(exactly: item.revision) else {
                throw VaultError.corruptedStore
            }
            record.revision = revision
            record.serverRevision = item.serverRevision.flatMap { Int(exactly: $0) }
            record.blob = item.blob
            record.updatedAt = item.updatedAt
            record.isTombstone = item.isDeleted
            record.isDirty = item.isDirty
            context.insert(record)
        }
        try context.save()
    }

    private func update(_ meta: VaultMeta, in context: ModelContext) throws {
        let record = try context.fetch(FetchDescriptor<MetaRecord>()).first ?? MetaRecord()
        record.formatVersion = Int(meta.formatVersion)
        record.vaultID = meta.vaultID
        record.createdAt = meta.createdAt
        record.kdfAlgorithm = Int(meta.parameters.algorithm.rawValue)
        record.kdfSalt = meta.parameters.salt
        record.kdfMemoryKiB = Int(meta.parameters.memoryKiB)
        record.kdfIterations = Int(meta.parameters.iterations)
        record.kdfParallelism = Int(meta.parameters.parallelism)
        record.wrappedVaultKey = meta.wrappedVaultKey
        record.wrappedVaultKeyRecovery = meta.wrappedVaultKeyRecovery
        record.deviceID = meta.deviceID
        context.insert(record)
    }

    private func record(id: UUID, in context: ModelContext) throws -> ItemRecord? {
        var descriptor = FetchDescriptor<ItemRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private static func value(_ record: ItemRecord) throws -> StoredItem {
        guard let revision = UInt64(exactly: record.revision) else {
            throw VaultError.corruptedStore
        }
        return StoredItem(
            id: record.id,
            revision: revision,
            serverRevision: record.serverRevision.flatMap { UInt64(exactly: $0) },
            blob: record.blob,
            updatedAt: record.updatedAt,
            isDeleted: record.isTombstone,
            isDirty: record.isDirty)
    }
}
