import Foundation
import VoltCrypto

@testable import VoltVault

/// `Store` in memory, able to fail on demand to simulate an interrupted write.
final class MemoryStore: Store, @unchecked Sendable {
    struct WriteFailure: Error {}

    private let lock = NSLock()
    private var storedMeta: VaultMeta?
    private var storedItems: [UUID: StoredItem] = [:]
    private var failing = false

    var failsWrites: Bool {
        get { lock.withLock { failing } }
        set { lock.withLock { failing = newValue } }
    }

    func meta() -> VaultMeta? {
        lock.withLock { storedMeta }
    }

    func items() -> [StoredItem] {
        lock.withLock { Array(storedItems.values) }
    }

    func item(id: UUID) -> StoredItem? {
        lock.withLock { storedItems[id] }
    }

    func write(meta: VaultMeta?, items: [StoredItem]) throws {
        try lock.withLock {
            guard !failing else { throw WriteFailure() }
            if let meta { storedMeta = meta }
            for item in items { storedItems[item.id] = item }
        }
    }
}

/// Cheapest parameters the policy accepts, to keep tests fast.
let fastParameters = KDFParameters(
    memoryKiB: KDFParameters.minimumMemoryKiB, iterations: KDFParameters.minimumIterations)

func password(_ text: String) throws -> SecretBytes {
    try SecretBytes.password(text)
}

let master = "correct horse"

func newVault(_ store: some Store = MemoryStore()) async throws -> (VaultSession, RecoveryKey) {
    let session = VaultSession(store: store)
    let recovery = try await session.create(
        password: password(master), parameters: fastParameters)
    return (session, recovery)
}

let sample = Item(
    name: "GitHub", username: "alice", password: "s3cret-sentinel",
    urls: ["https://github.com"], tags: ["dev"], createdAt: 1_767_225_600)

/// `BiometricKeyStore` in memory, without any prompt.
final class MemoryBiometrics: BiometricKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [UUID: Data] = [:]
    private var hook: (@Sendable () async -> Void)?

    var saved: Data? { lock.withLock { keys.values.first } }

    /// Runs while the prompt would be on screen.
    var duringPrompt: (@Sendable () async -> Void)? {
        get { lock.withLock { hook } }
        set { lock.withLock { hook = newValue } }
    }

    func hasKey(vaultID: UUID) -> Bool {
        lock.withLock { keys[vaultID] != nil }
    }

    func save(_ key: SecretBytes, vaultID: UUID) throws {
        let data = try key.withUnsafeBytes { Data($0) }
        lock.withLock { keys[vaultID] = data }
    }

    func load(vaultID: UUID, reason: String) async throws -> SecretBytes {
        await duringPrompt?()
        guard let data = lock.withLock({ keys[vaultID] }) else { throw BiometricError.notAvailable }
        return SecretBytes(copying: data)
    }

    func delete(vaultID: UUID) throws {
        lock.withLock { keys[vaultID] = nil }
    }
}
