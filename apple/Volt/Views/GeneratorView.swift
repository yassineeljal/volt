import SwiftUI
import VoltTools

struct GeneratorView: View {
    private enum Mode: Hashable {
        case characters
        case words
    }

    let use: (String) -> Void
    @State private var mode = Mode.characters
    @State private var options = PasswordGenerator.Options()
    @State private var wordCount = 5
    @State private var result = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(result)
                        .font(.title3.monospaced())
                        .accessibilityIdentifier("generatedPassword")
                    Button("Another one", systemImage: "arrow.clockwise", action: generate)
                }
                Picker("Kind", selection: $mode) {
                    Text("Characters").tag(Mode.characters)
                    Text("Words").tag(Mode.words)
                }
                .pickerStyle(.segmented)
                if mode == .characters {
                    Stepper(
                        "Length: \(options.length)", value: $options.length,
                        in: PasswordGenerator.Options.lengths)
                    Toggle("Lowercase letters", isOn: $options.usesLowercase)
                    Toggle("Uppercase letters", isOn: $options.usesUppercase)
                    Toggle("Digits", isOn: $options.usesDigits)
                    Toggle("Symbols", isOn: $options.usesSymbols)
                } else {
                    Stepper(
                        "Words: \(wordCount)", value: $wordCount,
                        in: PasswordGenerator.passphraseLengths)
                }
            }
            .navigationTitle("Generator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use") {
                        use(result)
                        dismiss()
                    }
                }
            }
            .onAppear(perform: generate)
            .onChange(of: mode) { generate() }
            .onChange(of: options) { generate() }
            .onChange(of: wordCount) { generate() }
        }
    }

    private func generate() {
        result =
            mode == .characters
            ? PasswordGenerator.password(options)
            : PasswordGenerator.passphrase(words: wordCount)
    }
}
