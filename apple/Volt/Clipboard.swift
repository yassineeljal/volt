import UIKit
import UniformTypeIdentifiers

enum Clipboard {
    /// Stays on this device and expires on its own.
    static func copy(_ text: String, expiringIn seconds: Int) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: [
                .localOnly: true, .expirationDate: Date().addingTimeInterval(TimeInterval(seconds)),
            ])
    }
}
