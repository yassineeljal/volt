import Foundation
import VoltCrypto
import VoltTools

extension AppModel {
    /// True once the vault key is wrapped under the new password.
    public func changePassword(current: String, new: String, confirmation: String) async -> Bool {
        guard accepts(new, confirmation: confirmation) else { return false }
        var changed = false
        await run {
            let parameters = try await self.newParameters()
            try await self.session.changePassword(
                current: SecretBytes.password(current), new: SecretBytes.password(new),
                parameters: parameters)
            self.rememberPasswordUnlock()
            changed = true
        }
        return changed
    }

    /// Sets `failure` when a new password is too weak or typed differently twice.
    func accepts(_ password: String, confirmation: String) -> Bool {
        guard PasswordStrength(password).isAcceptableForMasterPassword else {
            failure = .weakPassword
            return false
        }
        guard password == confirmation else {
            failure = .passwordMismatch
            return false
        }
        return true
    }

    func newParameters() async throws -> KDFParameters {
        let newParameters = environment.newParameters
        return try await Task.detached { try newParameters() }.value
    }
}
