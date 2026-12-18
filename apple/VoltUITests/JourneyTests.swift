import XCTest

final class JourneyTests: XCTestCase {
    private let password = "correct horse battery staple"

    @MainActor
    func testCreateAddCopyLockUnlockAndDelete() {
        let app = createVault()
        let add = app.buttons["Add item"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        type("GitHub", into: app.textFields["Name"])
        type("alice", into: app.textFields["Username"])
        app.buttons["Generate a password"].tap()
        let generated = app.staticTexts["generatedPassword"]
        XCTAssertTrue(generated.waitForExistence(timeout: 5))
        attach(app, "3-generator")
        app.buttons["Words"].tap()
        // Reads the bundled wordlist: five words and four separators.
        let fiveWords = NSPredicate(format: "label MATCHES %@", "([a-z-]+-){4,}[a-z-]+")
        expectation(for: fiveWords, evaluatedWith: generated)
        waitForExpectations(timeout: 5)
        app.buttons["Use"].tap()
        app.buttons["Save"].tap()

        // Saving a login must not make iOS offer to keep its password.
        XCTAssertFalse(app.sheets.firstMatch.waitForExistence(timeout: 5))

        let row = app.staticTexts["GitHub"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        attach(app, "4-list")
        row.tap()
        let copy = app.buttons.matching(identifier: "Copy").element(boundBy: 1)
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Hidden"].exists)
        copy.tap()
        attach(app, "5-detail")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Lock"].tap()
        let unlock = app.buttons["Unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 10))
        type(password, into: app.secureTextFields["Master password"])
        attach(app, "6-locked")
        unlock.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 30))

        row.tap()
        app.buttons["Delete item"].tap()
        app.buttons["Delete"].tap()
        // Back on the list, not on an empty detail screen.
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        XCTAssertFalse(row.exists)
    }

    /// Needs Face ID enrolled and matching faces sent to the simulator, so it is skipped otherwise.
    @MainActor
    func testUnlockWithBiometrics() throws {
        let app = createVault(arguments: ["-ui-testing-keychain"])
        app.buttons["Settings"].tap()
        let toggle = app.switches["Unlock with biometrics"]
        try XCTSkipUnless(toggle.waitForExistence(timeout: 5), "Biometrics are not enrolled")
        toggle.switches.firstMatch.tap()
        attach(app, "7-settings")
        XCTAssertEqual(toggle.value as? String, "1")
        app.buttons["Done"].tap()

        app.buttons["Lock"].tap()
        let biometrics = app.buttons["Unlock with biometrics"]
        XCTAssertTrue(biometrics.waitForExistence(timeout: 10))
        biometrics.tap()
        // The first use asks for the permission.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        if alert.waitForExistence(timeout: 3) {
            alert.buttons.element(boundBy: 1).tap()
        }
        XCTAssertTrue(app.buttons["Add item"].waitForExistence(timeout: 20))
    }

    @MainActor
    func testOneTimeCodeHistoryAndPasswordChange() {
        let app = createVault()
        app.buttons["Add item"].tap()
        type("Example", into: app.textFields["Name"])
        type("first password", into: app.secureTextFields["Password"])
        // The RFC 6238 seed in base32: a test value.
        type(
            "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ",
            into: app.secureTextFields["One-time code setup key"])
        app.buttons["Save"].tap()

        let row = app.staticTexts["Example"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.buttons["Copy code"].waitForExistence(timeout: 5))
        attach(app, "8-one-time-code")

        app.buttons["Edit"].tap()
        let field = app.secureTextFields["Password"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        // Typing in a secure field that already has a value replaces it.
        field.typeText("second password")
        app.buttons["Save"].tap()
        let history = app.staticTexts["Password history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        attach(app, "9-history")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Settings"].tap()
        attach(app, "10-settings")
        app.buttons["Change master password"].tap()
        let next = "another long passphrase"
        type(password, into: app.secureTextFields["Current password"])
        type(next, into: app.secureTextFields["New password"])
        type(next, into: app.secureTextFields["Repeat the new password"])
        app.buttons["Change password"].tap()
        XCTAssertTrue(app.buttons["Export items"].waitForExistence(timeout: 30))

        app.buttons["Export items"].tap()
        type(next, into: app.secureTextFields["Export password"])
        type(next, into: app.secureTextFields["Repeat the export password"])
        type(next, into: app.secureTextFields["Master password"])
        attach(app, "11-export")
        app.buttons["Export"].tap()
        // The system panel that asks where to save the file.
        let save = app.buttons.matching(NSPredicate(format: "label IN %@", ["Save", "Move"]))
        XCTAssertTrue(save.firstMatch.waitForExistence(timeout: 30))
        attach(app, "12-save-panel")
        save.firstMatch.tap()
        // A file of the same name is left by an earlier run.
        let replace = app.buttons["Replace"]
        if replace.waitForExistence(timeout: 3) {
            replace.tap()
        }
        XCTAssertTrue(app.staticTexts["Items exported: 1"].waitForExistence(timeout: 20))
    }

    @MainActor
    func testAccessibility() throws {
        let app = launch()
        try audit(app, "onboarding")
        completeOnboarding(app)
        try audit(app, "empty list")

        app.buttons["Add item"].tap()
        XCTAssertTrue(app.textFields["Name"].waitForExistence(timeout: 5))
        try audit(app, "editor")
        type("Example", into: app.textFields["Name"])
        type("GEZDGNBVGY3TQOJQ", into: app.secureTextFields["One-time code setup key"])
        app.buttons["Save"].tap()

        app.staticTexts["Example"].tap()
        XCTAssertTrue(app.buttons["Copy code"].waitForExistence(timeout: 5))
        try audit(app, "detail")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        try audit(app, "settings")
        app.buttons["Done"].tap()
        app.buttons["Lock"].tap()
        XCTAssertTrue(app.buttons["Unlock"].waitForExistence(timeout: 10))
        try audit(app, "locked")
    }

    @MainActor
    func testFrenchWithLargeText() {
        let app = launch(
            arguments: [
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL",
            ], language: "fr")
        XCTAssertTrue(app.staticTexts["Bienvenue"].waitForExistence(timeout: 10))
        attach(app, "13-french-large")
        XCTAssertTrue(app.secureTextFields["Mot de passe principal"].exists)
    }

    /// Contrast, text size and clipping findings come from system bar buttons, placeholders and
    /// footers: they are reported but do not fail the test. Everything else does.
    @MainActor
    private func audit(_ app: XCUIApplication, _ screen: String) throws {
        attach(app, "audit-\(screen)")
        let reportedOnly: XCUIAccessibilityAuditType = [.contrast, .dynamicType, .textClipped]
        try app.performAccessibilityAudit { issue in
            // Attached to the report, so that a failure says where to look.
            let note = XCTAttachment(
                string:
                    "\(screen): \(issue.compactDescription) \(String(describing: issue.element))")
            note.name = "issue-\(screen)"
            note.lifetime = .keepAlways
            self.add(note)
            return reportedOnly.contains(issue.auditType)
        }
    }

    /// Launches on an empty vault.
    @MainActor
    private func launch(arguments: [String] = [], language: String = "en") -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments =
            ["-ui-testing", "-AppleLanguages", "(\(language))", "-AppleLocale", language]
            + arguments
        app.launch()
        return app
    }

    /// Launches on an empty vault and goes through the onboarding.
    @MainActor
    private func createVault(arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments: arguments)
        completeOnboarding(app)
        return app
    }

    @MainActor
    private func completeOnboarding(_ app: XCUIApplication) {

        type(password, into: app.secureTextFields["Master password"])
        type(password, into: app.secureTextFields["Repeat the password"])
        attach(app, "1-onboarding")
        app.buttons["Create vault"].tap()

        let key = app.staticTexts["recoveryKey"]
        XCTAssertTrue(key.waitForExistence(timeout: 30))
        attach(app, "2-recovery")
        type(String(key.label.suffix(9)), into: app.textFields["lastGroups"])
        app.buttons["I wrote it down"].tap()
        XCTAssertTrue(app.buttons["Add item"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func type(_ text: String, into field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 10), "\(field) is missing")
        field.tap()
        field.typeText(text)
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
