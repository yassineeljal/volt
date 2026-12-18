import UIKit

/// Hides the content in the app switcher. It is a window of its own so that it also covers sheets.
@MainActor
final class PrivacyShield {
    private var window: UIWindow?

    func show() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard window == nil, let scene = scenes.first else { return }
        let controller = UIViewController()
        controller.view = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        let cover = UIWindow(windowScene: scene)
        cover.rootViewController = controller
        cover.windowLevel = .alert + 1
        cover.isHidden = false
        window = cover
    }

    func hide() {
        window?.isHidden = true
        window = nil
    }
}
