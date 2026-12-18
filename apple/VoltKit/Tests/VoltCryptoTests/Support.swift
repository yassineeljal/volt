import Foundation

@testable import VoltCrypto

extension Data {
    init(hex: String) {
        var data = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            data.append(UInt8(hex[index..<next], radix: 16)!)
            index = next
        }
        self = data
    }
}

extension SecretBytes {
    var data: Data {
        get throws { try withUnsafeBytes { Data($0) } }
    }
}

func secret(hex: String) -> SecretBytes {
    SecretBytes(copying: Data(hex: hex))
}

/// Cheapest parameters the policy accepts, to keep tests fast.
func floorParameters(salt: Data = KDFParameters.newSalt()) -> KDFParameters {
    KDFParameters(
        memoryKiB: KDFParameters.minimumMemoryKiB,
        iterations: KDFParameters.minimumIterations,
        salt: salt
    )
}

/// Every copy of `data` with exactly one byte changed.
func singleByteTamperings(of data: Data) -> [Data] {
    data.indices.map { index in
        var copy = data
        copy[index] ^= 0x01
        return copy
    }
}
