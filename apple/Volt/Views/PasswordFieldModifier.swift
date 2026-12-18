import SwiftUI

extension View {
    /// Stops iOS from offering to save what is typed here in its own password store.
    ///
    /// Without a content type, a password field that leaves the screen brings up the system
    /// "Save password?" sheet. Declaring a one-time code is the way to opt out of it.
    func keptOutOfSystemPasswords() -> some View {
        textContentType(.oneTimeCode)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }
}
