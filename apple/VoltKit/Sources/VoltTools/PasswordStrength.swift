import Foundation

/// A rough estimate, meant to steer people away from weak master passwords. It is not a proof that a
/// password is strong.
public struct PasswordStrength: Equatable, Sendable {
    public enum Level: Int, Comparable, Sendable {
        case weak
        case fair
        case strong

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public static let minimumLength = 12

    public let bits: Double
    public let level: Level
    /// Long and unpredictable enough to protect a vault.
    public let isAcceptableForMasterPassword: Bool

    /// Words that add almost nothing to a password.
    private static let common = [
        "password", "motdepasse", "azerty", "qwerty", "welcome", "letmein", "iloveyou", "admin",
    ]

    public init(_ password: String) {
        var reduced = password.lowercased()
        for word in Self.common {
            reduced = reduced.replacingOccurrences(of: word, with: "*")
        }
        // Repeats and runs such as "aaaa" or "1234" count for a quarter of a character.
        var length = 0.0
        var previous: UInt32?
        for scalar in reduced.unicodeScalars {
            let isPredictable = previous.map { abs(Int($0) - Int(scalar.value)) <= 1 } ?? false
            length += isPredictable ? 0.25 : 1
            previous = scalar.value
        }
        bits = length * log2(Double(max(Self.poolSize(of: password), 2)))
        level = bits < 50 ? .weak : (bits < 75 ? .fair : .strong)
        isAcceptableForMasterPassword = password.count >= Self.minimumLength && level > .weak
    }

    private static func poolSize(of password: String) -> Int {
        var pool = 0
        if password.contains(where: { $0.isASCII && $0.isLowercase }) { pool += 26 }
        if password.contains(where: { $0.isASCII && $0.isUppercase }) { pool += 26 }
        if password.contains(where: { $0.isASCII && $0.isNumber }) { pool += 10 }
        if password.contains(where: { $0.isASCII && !$0.isLetter && !$0.isNumber }) { pool += 33 }
        if password.contains(where: { !$0.isASCII }) { pool += 64 }
        return pool
    }
}
