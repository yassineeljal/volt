import Foundation

/// Random passwords and passphrases, drawn from the system's secure random generator.
public enum PasswordGenerator {
    public struct Options: Equatable, Sendable {
        public static let lengths = 8...64

        public var length: Int
        public var usesLowercase: Bool
        public var usesUppercase: Bool
        public var usesDigits: Bool
        public var usesSymbols: Bool

        public init(
            length: Int = 20, usesLowercase: Bool = true, usesUppercase: Bool = true,
            usesDigits: Bool = true, usesSymbols: Bool = true
        ) {
            self.length = length
            self.usesLowercase = usesLowercase
            self.usesUppercase = usesUppercase
            self.usesDigits = usesDigits
            self.usesSymbols = usesSymbols
        }

        var alphabets: [String] {
            var alphabets: [String] = []
            if usesLowercase { alphabets.append("abcdefghijklmnopqrstuvwxyz") }
            if usesUppercase { alphabets.append("ABCDEFGHIJKLMNOPQRSTUVWXYZ") }
            if usesDigits { alphabets.append("0123456789") }
            if usesSymbols { alphabets.append("!#$%&*+-.:;=?@^_~") }
            return alphabets
        }
    }

    public static let passphraseLengths = 4...10

    /// Uses every selected kind of character at least once. The length is clamped to
    /// `Options.lengths`, and lowercase letters are used if nothing is selected.
    public static func password(_ options: Options) -> String {
        let selected = options.alphabets.isEmpty ? Options().alphabets : options.alphabets
        let length = min(
            max(options.length, Options.lengths.lowerBound), Options.lengths.upperBound)
        let pool = Array(selected.joined())
        var generator = SystemRandomNumberGenerator()
        // Draws again until every kind is present, which keeps all valid passwords equally likely.
        while true {
            let characters = (0..<length).map { _ in
                pool[Int.random(in: pool.indices, using: &generator)]
            }
            if selected.allSatisfy({ kind in characters.contains(where: kind.contains) }) {
                return String(characters)
            }
        }
    }

    /// Words from the EFF large list, about 12.9 bits each.
    public static func passphrase(words count: Int, separator: String = "-") -> String {
        let count = min(max(count, passphraseLengths.lowerBound), passphraseLengths.upperBound)
        var generator = SystemRandomNumberGenerator()
        return (0..<count)
            .map { _ in words[Int.random(in: words.indices, using: &generator)] }
            .joined(separator: separator)
    }

    static let words: [String] = {
        guard
            let url = Bundle.module.url(
                forResource: "eff-large-wordlist", withExtension: "txt", subdirectory: "Resources"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { preconditionFailure("the bundled wordlist is missing") }
        return text.split(separator: "\n").map(String.init)
    }()
}
