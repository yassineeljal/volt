import CryptoKit
import Foundation

/// Time-based one-time codes (RFC 6238). See `docs/FORMAT.md` for the accepted setups.
public struct TOTP: Equatable, Sendable {
    public enum Algorithm: String, Sendable {
        case sha1 = "SHA1"
        case sha256 = "SHA256"
        case sha512 = "SHA512"
    }

    let secret: Data
    public let algorithm: Algorithm
    public let digits: Int
    /// Seconds.
    public let period: Int

    init?(secret: Data, algorithm: Algorithm = .sha1, digits: Int = 6, period: Int = 30) {
        guard !secret.isEmpty, (6...8).contains(digits), (1...300).contains(period) else {
            return nil
        }
        self.secret = secret
        self.algorithm = algorithm
        self.digits = digits
        self.period = period
    }

    /// Reads an `otpauth://totp/` URI or a bare base32 secret. Nil if neither.
    public init?(_ setup: String) {
        let text = setup.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.contains("://") else {
            guard let secret = Self.decodeBase32(text) else { return nil }
            self.init(secret: secret)
            return
        }
        guard let url = URLComponents(string: text), url.scheme?.lowercased() == "otpauth",
            url.host?.lowercased() == "totp"
        else { return nil }
        var values: [String: String] = [:]
        for item in url.queryItems ?? [] {
            values[item.name.lowercased()] = item.value
        }
        guard let secret = values["secret"].flatMap(Self.decodeBase32),
            let algorithm = Algorithm(rawValue: values["algorithm"]?.uppercased() ?? "SHA1"),
            let digits = Int(values["digits"] ?? "6"),
            let period = Int(values["period"] ?? "30")
        else { return nil }
        self.init(secret: secret, algorithm: algorithm, digits: digits, period: period)
    }

    public func code(at date: Date) -> String {
        let counter = UInt64(max(0, date.timeIntervalSince1970)) / UInt64(period)
        let message = withUnsafeBytes(of: counter.bigEndian) { Data($0) }
        let key = SymmetricKey(data: secret)
        let digest: Data =
            switch algorithm {
            case .sha1: Data(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
            case .sha256: Data(HMAC<SHA256>.authenticationCode(for: message, using: key))
            case .sha512: Data(HMAC<SHA512>.authenticationCode(for: message, using: key))
            }
        // Dynamic truncation, RFC 4226 section 5.3.
        let bytes = [UInt8](digest)
        let offset = Int(bytes[bytes.count - 1] & 0x0f)
        let word = bytes[offset..<offset + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        var modulus: UInt32 = 1
        for _ in 0..<digits { modulus *= 10 }
        let text = String((word & 0x7fff_ffff) % modulus)
        return String(repeating: "0", count: digits - text.count) + text
    }

    /// Time left before the code changes, from 1 to `period`.
    public func secondsRemaining(at date: Date) -> Int {
        period - Int(max(0, date.timeIntervalSince1970)) % period
    }

    /// RFC 4648, ignoring case, spaces, hyphens and padding.
    static func decodeBase32(_ text: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
        var cleaned = text.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        while cleaned.hasSuffix("=") { cleaned.removeLast() }
        var output = Data()
        var buffer: UInt32 = 0
        var bits = 0
        for character in cleaned.utf8 {
            guard let value = alphabet.firstIndex(of: character) else { return nil }
            buffer = (buffer << 5 | UInt32(value)) & 0xffff
            bits += 5
            if bits >= 8 {
                bits -= 8
                output.append(UInt8(truncatingIfNeeded: buffer >> bits))
            }
        }
        return output.isEmpty ? nil : output
    }
}

extension TOTP: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "<redacted>" }
    public var debugDescription: String { "<redacted>" }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
