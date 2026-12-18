import Foundation

/// Binary AAD encodings: an ASCII label, then fixed-width big-endian fields.
enum AdditionalData {
    static func vaultKeyWrap(vaultID: UUID, formatVersion: UInt8, parameters: KDFParameters) -> Data
    {
        var data = header("volt/vk-wrap/v1", vaultID: vaultID, formatVersion: formatVersion)
        data.append(parameters.algorithm.rawValue)
        append(parameters.memoryKiB, to: &data)
        append(parameters.iterations, to: &data)
        data.append(parameters.parallelism)
        return data
    }

    static func vaultKeyRecovery(vaultID: UUID, formatVersion: UInt8) -> Data {
        header("volt/vk-recovery/v1", vaultID: vaultID, formatVersion: formatVersion)
    }

    static func export(version: UInt8, parameters: KDFParameters) -> Data {
        var data = Data("volt/export/v1".utf8)
        data.append(version)
        data.append(parameters.algorithm.rawValue)
        append(parameters.memoryKiB, to: &data)
        append(parameters.iterations, to: &data)
        data.append(parameters.parallelism)
        return data
    }

    /// Tombstones carry one more byte, so a live blob never opens as deleted, nor the reverse.
    static func item(
        vaultID: UUID, formatVersion: UInt8, itemID: UUID, revision: UInt64, isDeleted: Bool
    ) -> Data {
        var data = header("volt/item/v1", vaultID: vaultID, formatVersion: formatVersion)
        withUnsafeBytes(of: itemID.uuid) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: revision.bigEndian) { data.append(contentsOf: $0) }
        if isDeleted {
            data.append(1)
        }
        return data
    }

    private static func header(_ label: String, vaultID: UUID, formatVersion: UInt8) -> Data {
        var data = Data(label.utf8)
        withUnsafeBytes(of: vaultID.uuid) { data.append(contentsOf: $0) }
        data.append(formatVersion)
        return data
    }

    private static func append(_ value: UInt32, to data: inout Data) {
        withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) }
    }
}
