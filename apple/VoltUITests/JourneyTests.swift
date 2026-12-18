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

    /// Launches on an empty vault and goes through the onboarding.
    @MainActor
    private func createVault(arguments: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing"] + arguments
        app.launch()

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
        return app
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
