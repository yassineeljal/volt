import Foundation

/// Public parameters of the password derivation, stored next to the vault.
public struct KDFParameters: Equatable, Sendable {
    public enum Algorithm: UInt8, Sendable {
        case argon2id13 = 1
    }

    /// Floor from the OWASP recommendation: 19 MiB and 2 iterations.
    public static let minimumMemoryKiB: UInt32 = 19 * 1024
    public static let minimumIterations: UInt32 = 2
    /// Ceiling so that forged parameters cannot exhaust the device.
    public static let maximumMemoryKiB: UInt32 = 1024 * 1024
    public static let maximumIterations: UInt32 = 20
    public static let defaultMemoryKiB: UInt32 = 64 * 1024
    public static let defaultIterations: UInt32 = 3
    public static let saltCount = 16

    public let algorithm: Algorithm
    public let memoryKiB: UInt32
    public let iterations: UInt32
    public let parallelism: UInt8
    public let salt: Data

    public init(
        algorithm: Algorithm = .argon2id13,
        memoryKiB: UInt32 = defaultMemoryKiB,
        iterations: UInt32 = defaultIterations,
        parallelism: UInt8 = 1,
        salt: Data = KDFParameters.newSalt()
    ) {
        self.algorithm = algorithm
        self.memoryKiB = memoryKiB
        self.iterations = iterations
        self.parallelism = parallelism
        self.salt = salt
    }

    public static func newSalt() -> Data {
        Libsodium.randomData(count: saltCount)
    }

    /// Must pass before any derivation, especially for parameters read from storage or a server.
    public func validate() throws {
        guard
            (Self.minimumMemoryKiB...Self.maximumMemoryKiB).contains(memoryKiB),
            (Self.minimumIterations...Self.maximumIterations).contains(iterations),
            parallelism == 1,
            salt.count == Self.saltCount
        else { throw CryptoError.invalidParameters }
    }

    /// Picks parameters close to `target` on this device, never below the floor.
    ///
    /// Memory starts at the default and only shrinks if the minimum iteration count is too slow.
    public static func calibrated(
        target: Duration = .milliseconds(500),
        measure: (KDFParameters) throws -> Duration = KDFParameters.measure
    ) rethrows -> KDFParameters {
        let salt = newSalt()
        var memory = defaultMemoryKiB
        var elapsed = try measure(
            KDFParameters(memoryKiB: memory, iterations: minimumIterations, salt: salt))
        while elapsed > target, memory > minimumMemoryKiB {
            memory = max(minimumMemoryKiB, memory / 4 * 3)
            elapsed = try measure(
                KDFParameters(memoryKiB: memory, iterations: minimumIterations, salt: salt))
        }
        let perIteration = elapsed / Int(minimumIterations)
        let wanted = target / perIteration
        let iterations = min(
            max(wanted, Double(minimumIterations)), Double(maximumIterations))
        return KDFParameters(memoryKiB: memory, iterations: UInt32(iterations), salt: salt)
    }

    /// Time taken by one derivation with these parameters.
    public static func measure(_ parameters: KDFParameters) throws -> Duration {
        let password = SecretBytes.random(count: 16)
        return try ContinuousClock().measure {
            _ = try Libsodium.argon2id(
                password: password,
                salt: parameters.salt,
                memoryKiB: parameters.memoryKiB,
                iterations: parameters.iterations,
                outputCount: Libsodium.keyCount
            )
        }
    }
}
