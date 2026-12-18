import SwiftUI
import VoltAppCore
import VoltVault

@main
struct VoltApp: App {
    @State private var model = Self.makeModel()
    @State private var shield = PrivacyShield()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if let model {
                    RootView()
                        .environment(model)
                        .onChange(of: scenePhase) { _, phase in
                            Task { await follow(phase, model: model) }
                        }
                        // Files are unreadable once the device is locked.
                        .onReceive(
                            NotificationCenter.default.publisher(
                                for: UIApplication.protectedDataWillBecomeUnavailableNotification)
                        ) { _ in
                            Task { await model.lock() }
                        }
                } else {
                    ContentUnavailableView(
                        "Volt cannot open its storage", systemImage: "exclamationmark.triangle")
                }
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.willResignActiveNotification)
            ) { _ in shield.show() }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.didBecomeActiveNotification)
            ) { _ in shield.hide() }
        }
    }

    private func follow(_ phase: ScenePhase, model: AppModel) async {
        switch phase {
        case .background: await model.enteredBackground()
        case .active: await model.becameActive()
        default: break
        }
    }

    private static func makeModel() -> AppModel? {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing") {
                return makeTestModel()
            }
        #endif
        // The App Group is where the AutoFill extension will read. Unsigned builds have none.
        let base =
            FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: "group.com.yassineeljal.volt")
            ?? URL.applicationSupportDirectory
        guard let store = try? SwiftDataStore(directory: base.appending(path: "Vault")) else {
            return nil
        }
        return AppModel(session: VaultSession(store: store, biometrics: KeychainKeyStore()))
    }

    #if DEBUG
        /// A vault that lives only as long as the process, so that UI tests start from nothing.
        private static func makeTestModel() -> AppModel? {
            let suite = "ui-testing"
            guard let store = try? SwiftDataStore.inMemory(),
                let defaults = UserDefaults(suiteName: suite)
            else { return nil }
            defaults.removePersistentDomain(forName: suite)
            // The real Keychain only on request: it needs biometrics enrolled in the simulator.
            let usesKeychain = ProcessInfo.processInfo.arguments.contains("-ui-testing-keychain")
            return AppModel(
                session: VaultSession(
                    store: store, biometrics: usesKeychain ? KeychainKeyStore() : nil),
                environment: AppModel.Environment(defaults: defaults))
        }
    #endif
}
