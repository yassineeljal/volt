import Foundation
import Observation
import VoltCrypto
import VoltTools
import VoltVault

/// State of the app. Views display it and call it; they hold no logic of their own.
@MainActor
@Observable
public final class AppModel {
    public enum Screen: Equatable, Sendable {
        case loading
        case onboarding
        /// The recovery key, shown once.
        case recovery(String)
        case locked
        case unlocked
    }

    public enum Failure: Error, Equatable, Sendable {
        case weakPassword
        case passwordMismatch
        case wrongPassword
        case biometricsFailed
        case storage
        case importUnrecognized
        case importDamaged
        case importTooLarge
        case importTooNew
        case importEncryptedElsewhere
    }

    public private(set) var screen = Screen.loading
    public private(set) var entries: [VaultSession.Entry] = []
    public private(set) var damagedCount = 0
    public private(set) var isBusy = false
    public var failure: Failure?
    public var query = ""
    public var selectedTag: String?

    /// Offered on the lock screen: enabled, and the password was given recently enough.
    public private(set) var canUseBiometrics = false
    public private(set) var isBiometricUnlockEnabled = false

    public var autoLockSeconds: Int {
        didSet { environment.defaults.set(autoLockSeconds, forKey: Key.autoLockSeconds) }
    }

    /// How long a copied value stays on the clipboard.
    public var clipboardSeconds: Int {
        didSet { environment.defaults.set(clipboardSeconds, forKey: Key.clipboardSeconds) }
    }

    /// What the model needs from the outside, replaceable in tests.
    public struct Environment {
        public var defaults: UserDefaults
        public var bootID: String
        public var now: () -> Date
        public var instant: () -> ContinuousClock.Instant
        public var newParameters: @Sendable () throws -> KDFParameters

        public init(
            defaults: UserDefaults = .standard,
            bootID: String = LockPolicy.currentBootID(),
            now: @escaping () -> Date = { Date() },
            instant: @escaping () -> ContinuousClock.Instant = { ContinuousClock().now },
            newParameters: @escaping @Sendable () throws -> KDFParameters = {
                try KDFParameters.calibrated()
            }
        ) {
            self.defaults = defaults
            self.bootID = bootID
            self.now = now
            self.instant = instant
            self.newParameters = newParameters
        }
    }

    private enum Key {
        static let autoLockSeconds = "autoLockSeconds"
        static let clipboardSeconds = "clipboardSeconds"
        static let passwordUnlock = "passwordUnlock"
        static let recoveryPending = "recoveryPending"
    }

    let session: VaultSession
    let environment: Environment
    private var backgroundedAt: ContinuousClock.Instant?

    public init(session: VaultSession, environment: Environment = Environment()) {
        self.session = session
        self.environment = environment
        autoLockSeconds = environment.defaults.object(forKey: Key.autoLockSeconds) as? Int ?? 60
        clipboardSeconds = environment.defaults.object(forKey: Key.clipboardSeconds) as? Int ?? 60
    }

    public var visibleEntries: [VaultSession.Entry] {
        entries.filter { $0.matches(query, tag: selectedTag) }
    }

    public var tags: [String] {
        Set(entries.flatMap(\.item.tags)).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
    }

    // MARK: - Creation and unlock

    public func start() async {
        do {
            if try await session.hasVault() {
                await refreshLockOptions()
                screen = .locked
            } else {
                screen = .onboarding
            }
        } catch {
            failure = .storage
        }
    }

    public func createVault(password: String, confirmation: String) async {
        guard PasswordStrength(password).isAcceptableForMasterPassword else {
            failure = .weakPassword
            return
        }
        guard password == confirmation else {
            failure = .passwordMismatch
            return
        }
        await run {
            let newParameters = self.environment.newParameters
            let parameters = try await Task.detached { try newParameters() }.value
            let recovery = try await self.session.create(
                password: SecretBytes.password(password), parameters: parameters)
            self.environment.defaults.set(true, forKey: Key.recoveryPending)
            self.rememberPasswordUnlock()
            self.screen = .recovery(try recovery.formatted())
        }
    }

    /// The user types the last two groups back to show that the key was written down.
    @discardableResult
    public func confirmRecoveryKey(lastGroups: String) async -> Bool {
        guard case .recovery(let expected) = screen else { return false }
        let prefix = expected.split(separator: "-").dropLast(2).joined()
        guard (try? RecoveryKey(parsing: prefix + lastGroups).formatted()) == expected else {
            return false
        }
        environment.defaults.set(false, forKey: Key.recoveryPending)
        await showVault()
        return true
    }

    public func unlock(password: String) async {
        await run {
            try await self.session.unlock(password: SecretBytes.password(password))
            self.rememberPasswordUnlock()
            if self.environment.defaults.bool(forKey: Key.recoveryPending) {
                // The key was shown but never confirmed, and it is not stored: make another.
                let recovery = try await self.session.renewRecoveryKey()
                self.screen = .recovery(try recovery.formatted())
            } else {
                await self.showVault()
            }
        }
    }

    public func unlockWithBiometrics(reason: String) async {
        guard canUseBiometrics else { return }
        await run {
            try await self.session.unlockWithBiometrics(reason: reason)
            await self.showVault()
        }
    }

    public func setBiometricUnlock(_ enabled: Bool) async {
        await run {
            if enabled {
                try await self.session.enableBiometricUnlock()
            } else {
                try await self.session.disableBiometricUnlock()
            }
        }
        isBiometricUnlockEnabled = (try? await session.isBiometricUnlockEnabled()) ?? false
    }

    // MARK: - Locking

    public func lock() async {
        guard screen == .unlocked || isShowingRecoveryKey else { return }
        // Forget the decrypted data before waiting for the session.
        entries = []
        damagedCount = 0
        query = ""
        selectedTag = nil
        backgroundedAt = nil
        canUseBiometrics = false
        // Nothing below may change the screen: the user can already be unlocking again.
        screen = .locked
        await session.lock()
        await refreshLockOptions()
    }

    public func enteredBackground() async {
        backgroundedAt = environment.instant()
        if autoLockSeconds == 0 {
            await lock()
        }
    }

    public func becameActive() async {
        guard let since = backgroundedAt else { return }
        backgroundedAt = nil
        let policy = LockPolicy(autoLockDelay: .seconds(autoLockSeconds))
        if policy.shouldLock(backgroundedAt: since, now: environment.instant()) {
            await lock()
        }
    }

    // MARK: - Items

    /// False if nothing was saved, so that the editor keeps what was typed.
    @discardableResult
    public func save(_ draft: ItemDraft, id: UUID?) async -> Bool {
        guard draft.isValid else { return false }
        var saved = false
        await run {
            if let id {
                try await self.session.update(id: id, with: draft.item())
            } else {
                try await self.session.add(draft.item())
            }
            saved = true
            try await self.reload()
        }
        return saved
    }

    public func delete(id: UUID) async {
        await run {
            try await self.session.delete(id: id)
            try await self.reload()
        }
    }

    // MARK: - Helpers

    private var isShowingRecoveryKey: Bool {
        if case .recovery = screen { true } else { false }
    }

    func rememberPasswordUnlock() {
        let unlock = LockPolicy.PasswordUnlock(date: environment.now(), bootID: environment.bootID)
        environment.defaults.set(try? JSONEncoder().encode(unlock), forKey: Key.passwordUnlock)
    }

    private func refreshLockOptions() async {
        let last = environment.defaults.data(forKey: Key.passwordUnlock)
            .flatMap { try? JSONDecoder().decode(LockPolicy.PasswordUnlock.self, from: $0) }
        isBiometricUnlockEnabled = (try? await session.isBiometricUnlockEnabled()) ?? false
        canUseBiometrics =
            isBiometricUnlockEnabled
            && !environment.defaults.bool(forKey: Key.recoveryPending)
            && !LockPolicy.requiresPassword(
                last: last, bootID: environment.bootID, now: environment.now())
    }

    private func showVault() async {
        isBiometricUnlockEnabled = (try? await session.isBiometricUnlockEnabled()) ?? false
        screen = .unlocked
        do {
            try await reload()
        } catch {
            failure = .storage
        }
    }

    func reload() async throws {
        let contents = try await session.contents()
        // The vault may have been locked while waiting.
        guard screen == .unlocked else { return }
        entries = contents.entries
        damagedCount = contents.corrupted.count
    }

    /// Runs one operation at a time and turns its error into something to show.
    func run(_ operation: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        failure = nil
        do {
            try await operation()
        } catch CryptoError.openFailed, CryptoError.invalidPassword {
            failure = .wrongPassword
        } catch BiometricError.cancelled {
            // Nothing to report: the password field is there.
        } catch is BiometricError {
            failure = .biometricsFailed
        } catch VaultError.locked {
            // Locked while the operation was waiting.
        } catch let error as ImportError {
            failure = Failure(error)
        } catch {
            failure = .storage
        }
    }
}
