import Testing

@testable import VoltTools

@Test(arguments: [8, 20, 64])
func passwordsHaveTheLengthAndEveryKind(length: Int) {
    let options = PasswordGenerator.Options(length: length)
    for _ in 0..<50 {
        let password = PasswordGenerator.password(options)
        #expect(password.count == length)
        #expect(password.allSatisfy { options.alphabets.joined().contains($0) })
        for kind in options.alphabets {
            let present = password.contains { kind.contains($0) }
            #expect(present)
        }
    }
}

@Test func passwordsRespectTheSelection() {
    let digits = PasswordGenerator.Options(
        length: 30, usesLowercase: false, usesUppercase: false, usesSymbols: false)
    let onlyDigits = PasswordGenerator.password(digits).allSatisfy { $0.isNumber }
    #expect(onlyDigits)

    let nothing = PasswordGenerator.Options(
        length: 1, usesLowercase: false, usesUppercase: false, usesDigits: false,
        usesSymbols: false)
    #expect(
        PasswordGenerator.password(nothing).count == PasswordGenerator.Options.lengths.lowerBound)
}

@Test func everyCharacterCanBeDrawn() {
    let options = PasswordGenerator.Options(length: 64)
    var seen: Set<Character> = []
    for _ in 0..<200 { seen.formUnion(PasswordGenerator.password(options)) }
    #expect(seen == Set(options.alphabets.joined()))
}

@Test func passphrasesUseTheWholeList() {
    #expect(PasswordGenerator.words.count == 7776)
    #expect(Set(PasswordGenerator.words).count == 7776)
    let words = PasswordGenerator.passphrase(words: 6, separator: " ").split(separator: " ")
    #expect(words.count == 6)
    #expect(words.allSatisfy { PasswordGenerator.words.contains(String($0)) })
    #expect(PasswordGenerator.passphrase(words: 1, separator: " ").split(separator: " ").count == 4)
}

@Test(arguments: [
    "", "short1!A", "aaaaaaaaaaaaaaaa", "123456789012", "password1234", "motdepasse12",
])
func weakMasterPasswordsAreRefused(password: String) {
    #expect(!PasswordStrength(password).isAcceptableForMasterPassword)
}

@Test(arguments: ["correct horse battery staple", "Tr0ub4dor&3xylophone", "vélo-nuage-forêt-41"])
func goodMasterPasswordsAreAccepted(password: String) {
    #expect(PasswordStrength(password).isAcceptableForMasterPassword)
}
