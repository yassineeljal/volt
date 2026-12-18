import Foundation
import Testing
import VoltCrypto

@testable import VoltVault

private let bitwarden = """
    {
      "encrypted": false,
      "folders": [{"id": "f1", "name": "Work"}],
      "items": [
        {
          "type": 1, "name": "GitHub", "folderId": "f1", "notes": null,
          "creationDate": "2026-01-01T00:00:00.123Z",
          "login": {
            "username": "alice", "password": "s3cret", "totp": "GEZDGNBV",
            "uris": [{"match": null, "uri": "https://github.com"}, {"uri": null}]
          },
          "fields": [
            {"name": "PIN", "value": "0000", "type": 1},
            {"name": "Linked", "value": null, "type": 3}
          ],
          "passwordHistory": [
            {"password": "oldest", "lastUsedDate": "2025-01-01T00:00:00Z"},
            {"password": "older", "lastUsedDate": "2026-01-01T00:00:00Z"}
          ]
        },
        {"type": 2, "name": "Note", "notes": "remember", "secureNote": {"type": 0}},
        {"type": 3, "name": "Card", "card": {}},
        {"type": 4, "name": "Identity", "identity": {}}
      ]
    }
    """

@Test func readsABitwardenExport() throws {
    let result = try Importer.read(Data(bitwarden.utf8))
    #expect(result.skipped == 2)
    let login = try #require(result.items.first)
    #expect(login.name == "GitHub")
    #expect(login.username == "alice")
    #expect(login.password == "s3cret")
    #expect(login.totp == "GEZDGNBV")
    #expect(login.urls == ["https://github.com"])
    #expect(login.tags == ["Work"])
    #expect(login.custom == [CustomField(key: "PIN", value: "0000", isHidden: true)])
    // Newest first, whatever the order in the file.
    #expect(
        login.passwordHistory == [
            PreviousPassword(value: "older", changedAt: 1_767_225_600),
            PreviousPassword(value: "oldest", changedAt: 1_735_689_600),
        ])
    #expect(login.createdAt == 1_767_225_600)
    #expect(login.notes == nil)
    let note = result.items[1]
    #expect(note.type == .note)
    #expect(note.notes == "remember")
}

@Test func readsAChromeExport() throws {
    let file =
        "\u{feff}name,url,username,password,note\r\n"
        + "GitHub,https://github.com/login,alice,\"a,b\"\"c\",\"two\r\nlines\"\r\n"
        + ",https://example.com/x,,pw,\r\n"
    let result = try Importer.read(Data(file.utf8))
    #expect(result.items.map(\.name) == ["GitHub", "example.com"])
    #expect(result.items[0].password == "a,b\"c")
    #expect(result.items[0].notes == "two\r\nlines")
    #expect(result.items[1].username == nil)
    #expect(result.items[1].notes == nil)
}

@Test func readsColumnsByNameWithoutANote() throws {
    let file = "Password,Name,URL,Username\npw,Site,https://site.example,bob"
    let item = try #require(try Importer.read(Data(file.utf8)).items.first)
    #expect(item.password == "pw")
    #expect(item.username == "bob")
    #expect(item.name == "Site")
}

@Test(arguments: [
    ("", ImportError.unrecognized),
    ("just some text", .unrecognized),
    ("a,b,c\n1,2,3", .unrecognized),
    ("name,url,username,password\n\"never closed", .unrecognized),
    ("name,url,username,password\nonly,three,columns", .invalid),
    ("{", .invalid),
    ("{}", .invalid),
    ("{\"items\": 3}", .invalid),
    ("{\"items\": [{\"name\": \"no type\"}]}", .invalid),
    ("{\"encrypted\": true, \"data\": \"x\"}", .encryptedElsewhere),
    ("{\"format\": \"volt-export\"}", .invalid),
    ("{\"format\": \"volt-export\", \"version\": 1}", .invalid),
    ("{\"format\": \"volt-export\", \"version\": 2, \"items\": []}", .newerVersion),
])
func refusesTwistedFiles(file: String, error: ImportError) {
    #expect(throws: error) { try Importer.read(Data(file.utf8)) }
}

@Test func refusesAFileThatIsTooLarge() {
    #expect(throws: ImportError.tooLarge) {
        try Importer.read(Data(count: Importer.maximumSize + 1))
    }
}

@Test(arguments: [
    "{\"items\": [{\"type\": \"s3cret-sentinel\"}]}",
    "name,url,username,password\ns3cret-sentinel",
])
func importErrorsDoNotQuoteTheFile(file: String) {
    do {
        _ = try Importer.read(Data(file.utf8))
        Issue.record("The file should be refused")
    } catch {
        var dumped = ""
        dump(error, to: &dumped)
        #expect(!"\(error) \(dumped)".contains("sentinel"))
    }
}

private func exportedVault(_ protection: ExportProtection) async throws -> ExportResult {
    let (session, _) = try await newVault()
    try await session.add(sample)
    return try await session.export(masterPassword: password(master), as: protection)
}

private func encryption() throws -> ExportProtection {
    .encrypted(password: try password("export password"), parameters: fastParameters)
}

@Test func anEncryptedExportComesBack() async throws {
    let export = try await exportedVault(encryption())
    #expect(export.itemCount == 1)
    let text = String(bytes: export.file, encoding: .utf8) ?? ""
    #expect(!text.contains("sentinel") && !text.contains("GitHub"))

    let store = MemoryStore()
    let (other, _) = try await newVault(store)
    await #expect(throws: ImportError.passwordRequired) {
        try await other.importItems(from: export.file)
    }
    await #expect(throws: ImportError.wrongPassword) {
        try await other.importItems(from: export.file, password: password("nope"))
    }
    #expect(store.items().isEmpty)

    let summary = try await other.importItems(
        from: export.file, password: password("export password"))
    #expect(summary == ImportSummary(added: 1, skipped: 0))
    #expect(try await other.contents().entries.map(\.item) == [sample])
}

@Test func aTamperedExportIsRefused() async throws {
    let export = try await exportedVault(encryption())
    var json = try #require(
        try JSONSerialization.jsonObject(with: export.file) as? [String: Any])
    var kdf = try #require(json["kdf"] as? [String: Any])

    kdf["t"] = 3
    json["kdf"] = kdf
    let weakened = try JSONSerialization.data(withJSONObject: json)
    #expect(throws: ImportError.wrongPassword) {
        try Importer.read(weakened, password: password("export password"))
    }

    // Parameters outside the policy are refused before any derivation.
    kdf["m"] = 4_000_000
    json["kdf"] = kdf
    let exhausting = try JSONSerialization.data(withJSONObject: json)
    #expect(throws: ImportError.invalid) {
        try Importer.read(exhausting, password: password("export password"))
    }
}

@Test func aCleartextExportComesBack() async throws {
    let export = try await exportedVault(.cleartext)
    #expect(try Importer.read(export.file).items == [sample])
}

@Test func exportingNeedsTheMasterPasswordAndAnUnlockedVault() async throws {
    let (session, _) = try await newVault()
    await #expect(throws: CryptoError.openFailed) {
        try await session.export(masterPassword: password("wrong one"), as: .cleartext)
    }
    await session.lock()
    await #expect(throws: VaultError.locked) {
        try await session.export(masterPassword: password(master), as: .cleartext)
    }
    await #expect(throws: VaultError.locked) {
        try await session.importItems(from: Data(bitwarden.utf8))
    }
}

@Test func aFailedImportAddsNothing() async throws {
    let store = MemoryStore()
    let (session, _) = try await newVault(store)
    store.failsWrites = true
    await #expect(throws: MemoryStore.WriteFailure.self) {
        try await session.importItems(from: Data(bitwarden.utf8))
    }
    #expect(store.items().isEmpty)
}

@Test func keepsFormerPasswords() async throws {
    let (session, _) = try await newVault()
    let id = try await session.add(sample)

    var item = sample
    item.name = "Renamed"
    try await session.update(id: id, with: item)
    #expect(try await session.item(id: id).passwordHistory.isEmpty)

    item.password = "second"
    try await session.update(id: id, with: item)
    var stored = try await session.item(id: id)
    #expect(stored.passwordHistory.map(\.value) == ["s3cret-sentinel"])

    // Removing the password, as turning the login into a note does, keeps it too.
    stored.password = nil
    try await session.update(id: id, with: stored)
    #expect(
        try await session.item(id: id).passwordHistory.map(\.value)
            == ["second", "s3cret-sentinel"])
}

@Test func theHistoryIsCapped() async throws {
    let (session, _) = try await newVault()
    let id = try await session.add(sample)
    for round in 1...(Item.passwordHistoryLimit + 3) {
        var item = try await session.item(id: id)
        item.password = "password \(round)"
        try await session.update(id: id, with: item)
    }
    let history = try await session.item(id: id).passwordHistory
    #expect(history.count == Item.passwordHistoryLimit)
    #expect(history.first?.value == "password \(Item.passwordHistoryLimit + 2)")
}
