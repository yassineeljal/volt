import Foundation
import Testing

@testable import VoltCrypto

@Test(arguments: [0, 1, 64, 4096])
func aeadRoundTripsRandomInput(size: Int) throws {
    let key = SecretBytes.random(count: 32)
    let plaintext = SecretBytes.random(count: size)
    let context = Data("context".utf8)

    let sealed = try AEAD.seal(plaintext, key: key, additionalData: context)
    let opened = try AEAD.open(sealed, key: key, additionalData: context)

    #expect(try opened.isEqual(to: plaintext))
    #expect(sealed.count == 24 + size + 16)
}

@Test func aeadRejectsAnyTampering() throws {
    let key = SecretBytes.random(count: 32)
    let context = Data("context".utf8)
    let sealed = try AEAD.seal(.random(count: 48), key: key, additionalData: context)

    for tampered in singleByteTamperings(of: sealed) {
        #expect(throws: CryptoError.openFailed) {
            try AEAD.open(tampered, key: key, additionalData: context)
        }
    }
    #expect(throws: CryptoError.openFailed) {
        try AEAD.open(sealed, key: .random(count: 32), additionalData: context)
    }
    #expect(throws: CryptoError.openFailed) {
        try AEAD.open(sealed, key: key, additionalData: Data("other".utf8))
    }
}

@Test func aeadRejectsTruncatedAndGarbageInput() {
    let key = SecretBytes.random(count: 32)
    for size in [0, 1, 23, 24, 39, 40, 200] {
        #expect(throws: CryptoError.openFailed) {
            try AEAD.open(Libsodium.randomData(count: size), key: key, additionalData: Data())
        }
    }
}

@Test func aeadUsesAFreshNonceEveryTime() throws {
    let key = SecretBytes.random(count: 32)
    let plaintext = SecretBytes.random(count: 16)
    var nonces = Set<Data>()
    for _ in 0..<1000 {
        let sealed = try AEAD.seal(plaintext, key: key, additionalData: Data())
        nonces.insert(Data(sealed.prefix(24)))
    }
    #expect(nonces.count == 1000)
}

@Test func subkeysDifferPerPurpose() throws {
    let input = SecretBytes.random(count: 32)
    let outputs = try Set(Subkey.allCases.map { try $0.derive(from: input).data })
    #expect(outputs.count == Subkey.allCases.count)
}

@Test(arguments: [
    KDFParameters(memoryKiB: KDFParameters.minimumMemoryKiB - 1),
    KDFParameters(memoryKiB: KDFParameters.maximumMemoryKiB + 1),
    KDFParameters(iterations: 1),
    KDFParameters(iterations: KDFParameters.maximumIterations + 1),
    KDFParameters(parallelism: 2),
    KDFParameters(salt: Data(count: 8)),
])
func parametersOutsideThePolicyAreRejected(parameters: KDFParameters) {
    #expect(throws: CryptoError.invalidParameters) { try parameters.validate() }
    #expect(throws: CryptoError.invalidParameters) {
        try KeyHierarchy.deriveMasterKeys(
            password: .random(count: 8), parameters: parameters)
    }
}

/// A simulated device whose derivation time is proportional to memory × iterations.
struct Device: Sendable {
    let nanosecondsPerKiB: Int
    let memoryKiB: UInt32
    let iterations: UInt32
}

private let devices: [Device] = [
    Device(nanosecondsPerKiB: 0, memoryKiB: 64 * 1024, iterations: 20),
    Device(nanosecondsPerKiB: 100, memoryKiB: 64 * 1024, iterations: 20),
    Device(nanosecondsPerKiB: 1000, memoryKiB: 64 * 1024, iterations: 7),
    Device(nanosecondsPerKiB: 10_000, memoryKiB: 20736, iterations: 2),
    Device(nanosecondsPerKiB: 1_000_000, memoryKiB: 19 * 1024, iterations: 2),
]

@Test(arguments: devices)
func calibrationStaysWithinThePolicy(device: Device) throws {
    let parameters = KDFParameters.calibrated { candidate in
        let work = Int(candidate.memoryKiB) * Int(candidate.iterations)
        return .nanoseconds(device.nanosecondsPerKiB * work)
    }
    try parameters.validate()
    #expect(parameters.memoryKiB == device.memoryKiB)
    #expect(parameters.iterations == device.iterations)
}
