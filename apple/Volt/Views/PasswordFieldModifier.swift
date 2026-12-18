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

/// A secret being typed, masked unless revealed.
struct SecretField: View {
    private let title: LocalizedStringKey
    @Binding private var text: String
    private let isRevealed: Bool

    init(_ title: LocalizedStringKey, text: Binding<String>, isRevealed: Bool = false) {
        self.title = title
        _text = text
        self.isRevealed = isRevealed
    }

    var body: some View {
        if isRevealed {
            TextField(title, text: $text)
                .keptOutOfSystemPasswords()
        } else {
            SecureField(title, text: $text)
                .keptOutOfSystemPasswords()
        }
    }
}

struct RevealButton: View {
    @Binding var isRevealed: Bool

    var body: some View {
        Button {
            isRevealed.toggle()
        } label: {
            Label(isRevealed ? "Hide" : "Reveal", systemImage: isRevealed ? "eye.slash" : "eye")
                .labelStyle(.iconOnly)
                // The smallest comfortable target.
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
    }
}
