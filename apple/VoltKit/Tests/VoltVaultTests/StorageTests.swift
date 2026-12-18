import Foundation
import Testing
import VoltCrypto

@testable import VoltVault

/// The item content of the Go vector, so that both encoders agree byte for byte.
@Test func itemJSONHasTheDocumentedForm() throws {
    let item = Item(
        name: "Café <&>", username: "alice", password: "p/w\"\\",
        urls: ["https://example.com/login"], tags: ["dev"],
        custom: [.init(key: "PIN", value: "0000", isHidden: true)],
        passwordHistory: [.init(value: "old", changedAt: 1_767_225_600)],
        createdAt: 1_767_225_600)
    let expected =
        #"{"created_at":1767225600,"custom":[{"hidden":true,"k":"PIN","v":"0000"}],"#
        + #""name":"Café <&>","password":"p/w\"\\","#
        + #""password_history":[{"changed_at":1767225600,"value":"old"}],"tags":["dev"],"#
        + #""type":"login","urls":["https://example.com/login"],"username":"alice"}"#
    let content = try ItemCoding.encode(item)
    #expect(try content.withUnsafeBytes { String(bytes: $0, encoding: .utf8) } == expected)
    #expect(try ItemCoding.decode(content) == item)
}

@Test func swiftDataStoreSurvivesReopening() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }

    let (session, _) = try await newVault(SwiftDataStore(directory: directory))
    let id = try await session.add(sample)
    var changed = sample
    changed.notes = "updated"
    try await session.update(id: id, with: changed)

    let store = try SwiftDataStore(directory: directory)
    #expect(try store.items().count == 1)
    #expect(try store.item(id: id)?.revision == 2)
    let reopened = VaultSession(store: store)
    try await reopened.unlock(password: password(master))
    #expect(try await reopened.item(id: id) == changed)
}

@Test func swiftDataStoreRoundTripsRecords() throws {
    let store = try SwiftDataStore.inMemory()
    #expect(try store.meta() == nil)
    var meta = VaultMeta(
        formatVersion: 1, vaultID: UUID(), createdAt: Date(timeIntervalSince1970: 1),
        parameters: fastParameters, wrappedVaultKey: Data([1]),
        wrappedVaultKeyRecovery: Data([2]), deviceID: UUID())
    var item = StoredItem(
        id: UUID(), revision: 3, serverRevision: 2, blob: Data([3]),
        updatedAt: Date(timeIntervalSince1970: 2), isDeleted: true, isDirty: true)
    try store.write(meta: meta, items: [item])
    #expect(try store.meta() == meta)
    #expect(try store.items() == [item])

    meta.wrappedVaultKey = Data([9])
    item.serverRevision = nil
    item.isDirty = false
    try store.write(meta: meta, items: [item])
    #expect(try store.meta() == meta)
    #expect(try store.items() == [item])
}
