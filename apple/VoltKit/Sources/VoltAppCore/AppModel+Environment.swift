import Foundation
import VoltCrypto
import VoltVault

extension AppModel {
    /// What the model needs from the outside, replaceable in tests.
    public struct Environment {
        public var defaults: UserDefaults
        public var bootID: String
        public var now: () -> Date
        public var instant: () -> ContinuousClock.Instant
        public var newParameters: @Sendable () throws -> KDFParameters
        /// Where an export waits for the user to choose its destination. Emptied after use.
        public var stagingDirectory: URL

        public init(
            defaults: UserDefaults = .standard,
            bootID: String = LockPolicy.currentBootID(),
            now: @escaping () -> Date = { Date() },
            instant: @escaping () -> ContinuousClock.Instant = { ContinuousClock().now },
            newParameters: @escaping @Sendable () throws -> KDFParameters = {
                try KDFParameters.calibrated()
            },
            stagingDirectory: URL = URL.temporaryDirectory.appending(path: "Export")
        ) {
            self.defaults = defaults
            self.bootID = bootID
            self.now = now
            self.instant = instant
            self.newParameters = newParameters
            self.stagingDirectory = stagingDirectory
        }
    }
}
