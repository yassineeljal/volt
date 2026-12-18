import Foundation

/// A free-form field of an item.
public struct CustomField: Codable, Equatable, Sendable {
    public var key: String
    public var value: String
    public var isHidden: Bool

    public init(key: String, value: String, isHidden: Bool = false) {
        self.key = key
        self.value = value
        self.isHidden = isHidden
    }

    enum CodingKeys: String, CodingKey {
        case key = "k"
        case value = "v"
        case isHidden = "hidden"
    }
}

/// A former password of an item.
public struct PreviousPassword: Codable, Equatable, Sendable {
    public var value: String
    /// Unix seconds.
    public var changedAt: Int64

    public init(value: String, changedAt: Int64) {
        self.value = value
        self.changedAt = changedAt
    }

    enum CodingKeys: String, CodingKey {
        case value
        case changedAt = "changed_at"
    }
}

/// The decrypted content of an item.
///
/// Fields are Swift `String`s, which cannot be wiped: a documented limit. The contents never show up
/// in `print`, string interpolation or `dump`.
public struct Item: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case login
        case note
    }

    public var type: Kind
    public var name: String
    public var username: String?
    public var password: String?
    public var urls: [String]
    public var notes: String?
    public var totp: String?
    public var tags: [String]
    public var custom: [CustomField]
    public var passwordHistory: [PreviousPassword]
    /// Unix seconds.
    public var createdAt: Int64

    public init(
        type: Kind = .login,
        name: String,
        username: String? = nil,
        password: String? = nil,
        urls: [String] = [],
        notes: String? = nil,
        totp: String? = nil,
        tags: [String] = [],
        custom: [CustomField] = [],
        passwordHistory: [PreviousPassword] = [],
        createdAt: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        self.type = type
        self.name = name
        self.username = username
        self.password = password
        self.urls = urls
        self.notes = notes
        self.totp = totp
        self.tags = tags
        self.custom = custom
        self.passwordHistory = passwordHistory
        self.createdAt = createdAt
    }

    public static let passwordHistoryLimit = 20

    /// Keeps the password of `previous` in the history if this version replaces or removes it.
    mutating func recordPasswordChange(from previous: Item, at date: Date) {
        guard let former = previous.password, !former.isEmpty, former != password else { return }
        let entry = PreviousPassword(value: former, changedAt: Int64(date.timeIntervalSince1970))
        passwordHistory = Array(([entry] + passwordHistory).prefix(Self.passwordHistoryLimit))
    }

    enum CodingKeys: String, CodingKey {
        case type, name, username, password, urls, notes, totp, tags, custom
        case passwordHistory = "password_history"
        case createdAt = "created_at"
    }
}

extension Item: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "<redacted>" }
    public var debugDescription: String { "<redacted>" }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

extension CustomField: CustomStringConvertible, CustomReflectable {
    public var description: String { "<redacted>" }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

extension PreviousPassword: CustomStringConvertible, CustomReflectable {
    public var description: String { "<redacted>" }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
