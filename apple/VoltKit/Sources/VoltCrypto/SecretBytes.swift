import Foundation

/// A fixed-size secret held outside Swift's copy-on-write storage and wiped on release.
///
/// Its contents never show up in `print`, string interpolation or `dump`.
public final class SecretBytes: @unchecked Sendable {
    public let count: Int
    // `buffer` and `wiped` are only touched while holding `lock`.
    private let buffer: UnsafeMutableRawBufferPointer
    private let lock = NSRecursiveLock()
    private var wiped = false

    /// Allocates `count` zeroed bytes and lets `body` fill them.
    public init(count: Int, initializingWith body: (UnsafeMutableRawBufferPointer) throws -> Void)
        rethrows
    {
        self.count = count
        let storage = UnsafeMutableRawBufferPointer.allocate(
            byteCount: max(count, 1), alignment: 16)
        storage.initializeMemory(as: UInt8.self, repeating: 0)
        buffer = UnsafeMutableRawBufferPointer(rebasing: storage[0..<count])
        // `deinit` also runs if `body` throws, so the buffer is wiped and freed.
        try body(buffer)
    }

    /// Copies `bytes`. The caller remains responsible for wiping the source.
    public convenience init(copying bytes: some ContiguousBytes) {
        let size = bytes.withUnsafeBytes { $0.count }
        self.init(count: size) { target in
            bytes.withUnsafeBytes { target.copyMemory(from: $0) }
        }
    }

    /// The master password as UTF-8 in Unicode NFC, so every device derives the same key.
    ///
    /// The source `String` cannot be wiped: a documented limit of Swift.
    public static func password(_ password: String) throws -> SecretBytes {
        var utf8 = Array(password.precomposedStringWithCanonicalMapping.utf8)
        defer { utf8.withUnsafeMutableBytes { Libsodium.zero($0) } }
        guard !utf8.isEmpty else { throw CryptoError.invalidPassword }
        return SecretBytes(copying: utf8)
    }

    public static func random(count: Int) -> SecretBytes {
        SecretBytes(count: count) { Libsodium.randomize($0) }
    }

    public var isWiped: Bool {
        lock.withLock { wiped }
    }

    public func withUnsafeBytes<Result>(_ body: (UnsafeRawBufferPointer) throws -> Result) throws
        -> Result
    {
        try lock.withLock {
            guard !wiped else { throw CryptoError.secretWiped }
            return try body(UnsafeRawBufferPointer(buffer))
        }
    }

    /// Zeroes the secret now. Any later access throws `CryptoError.secretWiped`.
    public func wipe() {
        lock.withLock {
            Libsodium.zero(buffer)
            wiped = true
        }
    }

    /// Constant-time comparison.
    public func isEqual(to other: SecretBytes) throws -> Bool {
        try withUnsafeBytes { mine in
            try other.withUnsafeBytes { theirs in
                Libsodium.constantTimeEquals(mine, theirs)
            }
        }
    }

    /// For tests only: true if the underlying memory holds only zeros.
    var isZeroFilled: Bool {
        lock.withLock { buffer.allSatisfy { $0 == 0 } }
    }

    deinit {
        Libsodium.zero(buffer)
        buffer.baseAddress?.deallocate()
    }
}

extension SecretBytes: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "<redacted>" }
    public var debugDescription: String { "<redacted>" }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
