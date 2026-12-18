import Foundation

/// When to lock, and when biometrics are no longer enough.
public struct LockPolicy: Equatable, Sendable {
    /// What is remembered about the last unlock made with the master password.
    public struct PasswordUnlock: Codable, Equatable, Sendable {
        public let date: Date
        public let bootID: String

        public init(date: Date, bootID: String) {
            self.date = date
            self.bootID = bootID
        }
    }

    public static let maximumPasswordAge: TimeInterval = 14 * 24 * 60 * 60

    /// Time in the background after which the vault locks. Zero locks at once.
    public var autoLockDelay: Duration

    public init(autoLockDelay: Duration = .seconds(60)) {
        self.autoLockDelay = autoLockDelay
    }

    public func shouldLock(
        backgroundedAt: ContinuousClock.Instant, now: ContinuousClock.Instant
    ) -> Bool {
        backgroundedAt.duration(to: now) >= autoLockDelay
    }

    /// True after a reboot, after `maximumPasswordAge`, or if the clock went back.
    public static func requiresPassword(
        last: PasswordUnlock?, bootID: String, now: Date
    ) -> Bool {
        guard let last, !bootID.isEmpty, last.bootID == bootID else { return true }
        let age = now.timeIntervalSince(last.date)
        return age < 0 || age > maximumPasswordAge
    }

    /// Identifier that changes at each boot. Empty if the system does not give it.
    public static func currentBootID() -> String {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else {
            return ""
        }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &buffer, &size, nil, 0) == 0 else { return "" }
        return String(bytes: buffer.prefix { $0 != 0 }, encoding: .utf8) ?? ""
    }
}
