import Foundation
import VoltCrypto

/// The keys of an unlocked vault. Only `VaultSession` holds one.
struct SessionKeys {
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
