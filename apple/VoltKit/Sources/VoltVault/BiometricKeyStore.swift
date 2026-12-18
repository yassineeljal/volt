import Foundation
import LocalAuthentication
import Security
import VoltCrypto

/// Keeps a copy of the vault key behind biometrics. One entry per vault.
public protocol BiometricKeyStore: Sendable {
    func hasKey(vaultID: UUID) -> Bool
    func save(_ key: SecretBytes, vaultID: UUID) throws
    /// Asks the user to authenticate.
    func load(vaultID: UUID, reason: String) async throws -> SecretBytes
    func delete(vaultID: UUID) throws
}

public enum BiometricError: Error, Equatable {
    case cancelled
    /// No entry, for instance because the enrolled faces or fingers changed.
    case notAvailable
    case keychain(OSStatus)
}

/// The Keychain entry is bound to the currently enrolled biometrics, to this device and to the
/// presence of a passcode. Without an explicit access group it goes into the first one of the
/// entitlements, which the app shares with the AutoFill extension.
public struct KeychainKeyStore: BiometricKeyStore {
    private let service: String

    public init(service: String = "com.yassineeljal.volt.vault-key") {
        self.service = service
    }

    public func hasKey(vaultID: UUID) -> Bool {
        let context = LAContext()
        context.interactionNotAllowed = true
        var query = baseQuery(vaultID)
        query[kSecUseAuthenticationContext] = context
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    public func save(_ key: SecretBytes, vaultID: UUID) throws {
        try delete(vaultID: vaultID)
        guard
            let access = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil)
        else { throw BiometricError.notAvailable }
        var query = baseQuery(vaultID)
        query[kSecAttrAccessControl] = access
        try key.withUnsafeBytes { bytes in
            query[kSecValueData] = Data(bytes)
            let status = SecItemAdd(query as CFDictionary, nil)
            guard status == errSecSuccess else { throw BiometricError.keychain(status) }
        }
    }

    public func load(vaultID: UUID, reason: String) async throws -> SecretBytes {
        // The call blocks while the system prompt is shown.
        try await Task.detached {
            let context = LAContext()
            context.localizedReason = reason
            context.localizedFallbackTitle = ""
            var query = baseQuery(vaultID)
            query[kSecReturnData] = true
            query[kSecUseAuthenticationContext] = context
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            switch status {
            case errSecSuccess:
                guard let data = result as? Data else { throw BiometricError.notAvailable }
                return SecretBytes(copying: data)
            case errSecUserCanceled, errSecAuthFailed:
                throw BiometricError.cancelled
            case errSecItemNotFound:
                throw BiometricError.notAvailable
            default:
                throw BiometricError.keychain(status)
            }
        }.value
    }

    public func delete(vaultID: UUID) throws {
        let status = SecItemDelete(baseQuery(vaultID) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw BiometricError.keychain(status)
        }
    }

    private func baseQuery(_ vaultID: UUID) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: vaultID.uuidString,
            kSecUseDataProtectionKeychain: true,
        ]
    }
}
