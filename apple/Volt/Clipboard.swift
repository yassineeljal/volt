import UIKit
import UniformTypeIdentifiers

enum Clipboard {
    static let lifetime: TimeInterval = 60

    /// Stays on this device and expires on its own.
    static func copy(_ text: String) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(lifetime)])
    }
}
