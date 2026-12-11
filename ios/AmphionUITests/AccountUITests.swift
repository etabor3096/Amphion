import XCTest

/// Account against the Auth emulator: the display name survives a relaunch, password and email changes need the
/// current password, and a Google account has no password option (US-15, P7-06). Start the emulator from `firebase/`
/// with `npx firebase emulators:start --only auth --project demo-amphion`. Without it this skips, unless
/// `AMPHION_REQUIRE_AUTH_EMULATOR` is set, as CI does.
@MainActor
final class AccountUITests: XCTestCase {
    private let app = XCUIApplication()
    private let password = "guitar123"

    override func setUp() async throws {
        continueAfterFailure = false
        var request = URLRequest(url: URL(string: "http://127.0.0.1:9099")!)
        request.timeoutInterval = 15
        // Asked up to three times: on a busy CI runner one probe has timed out while the emulator was running.
        var running = false
        for attempt in 0..<3 where !running {
            if attempt > 0 { try await Task.sleep(for: .seconds(2)) }
            running = (try? await URLSession.shared.data(for: request)) != nil
        }
        if !running {
            if ProcessInfo.processInfo.environment["AMPHION_REQUIRE_AUTH_EMULATOR"] != nil {
                XCTFail("The Auth emulator is not running on port 9099.")
            }
            throw XCTSkip("The Auth emulator is not running on port 9099.")
        }
        app.launchArguments += ["-use-auth-emulator", "-appearance", "light"]
    }

    func testTheDisplayNameIsKeptAfterARelaunch() {
        let email = newEmail()
        createAccount(email: email)
        openAccount()
        XCTAssertEqual(app.staticTexts["sign-in-method"].label, "Email and password")
        XCTAssertFalse(app.staticTexts["managed-by"].exists)
        screenshot("account-email-after")

        let name = app.textFields["display-name"]
        XCTAssertEqual(name.value as? String, "Ana")
        name.tapUntilFocused()
        name.clearAndType("Ana B\n")
        // The name is stored in the background; wait until the app says it is saved before quitting.
        let notice = app.staticTexts["account-notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 30))
        XCTAssertEqual(notice.label, "Name saved.")

        app.terminate()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 30))
        openAccount()
        XCTAssertEqual(app.textFields["display-name"].value as? String, "Ana B")
    }

    func testChangingThePasswordNeedsTheCurrentOne() {
        createAccount(email: newEmail())
        openAccount()
        app.buttons["change-password"].tap()

        XCTAssertFalse(app.buttons["save-password"].isEnabled)
        typePassword("guitar124", into: "current-password", title: "current password")
        typePassword("newGuitar456", into: "new-password", title: "new password")
        typePassword("newGuitar456", into: "confirm-password", title: "confirm new password")
        screenshot("change-password-after")
        app.buttons["save-password"].tapClearOfKeyboard(in: app)
        XCTAssertTrue(app.staticTexts["account-error"].waitForExistence(timeout: 30))
        XCTAssertEqual(app.staticTexts["account-error"].label, "That isn't your current password. Check it and try again.")
        screenshot("change-password-wrong-after")

        app.textFields["current-password"].tapUntilFocused()
        app.textFields["current-password"].typeText(password)
        app.buttons["save-password"].tapClearOfKeyboard(in: app)
        XCTAssertTrue(app.staticTexts["account-notice"].waitForExistence(timeout: 30))
        XCTAssertEqual(app.staticTexts["account-notice"].label, "Password updated.")
    }

    func testChangingTheEmailNeedsTheCurrentPasswordAndSendsALink() {
        createAccount(email: newEmail())
        openAccount()
        app.buttons["change-email"].tap()

        XCTAssertTrue(app.textFields["new-email"].waitForExistence(timeout: 5))
        app.textFields["new-email"].tapUntilFocused()
        app.textFields["new-email"].typeText(newEmail())
        XCTAssertFalse(app.buttons["send-email-link"].isEnabled, "the current password is required")
        typePassword(password, into: "current-password", title: "current password")
        screenshot("change-email-after")
        app.buttons["send-email-link"].tapClearOfKeyboard(in: app)

        XCTAssertTrue(app.staticTexts["email-link-sent"].waitForExistence(timeout: 30))
        screenshot("change-email-sent-after")
        app.buttons["done"].tap()
        XCTAssertTrue(app.buttons["change-email"].waitForExistence(timeout: 5))
    }

    func testAGoogleAccountIsManagedByGoogleWithNoPasswordOption() {
        let email = "player-\(UUID().uuidString.prefix(8).lowercased())@gmail.com"
        app.launchArguments += ["-uitest-google-email", email]
        app.launch()
        signOutIfSignedIn()
        app.buttons["continue-with-google"].tap()
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Settings"].tap()
        screenshot("account-card-google-after")
        openAccount()

        XCTAssertEqual(app.staticTexts["sign-in-method"].label, "Sign in with Google")
        XCTAssertEqual(app.staticTexts["managed-by"].label, "Managed by Google")
        XCTAssertFalse(app.buttons["change-password"].exists)
        XCTAssertFalse(app.buttons["change-email"].exists)
        screenshot("account-google-after")
    }

    // MARK: - Steps

    private func newEmail() -> String { "player-\(UUID().uuidString.prefix(8).lowercased())@example.com" }

    private func createAccount(email: String) {
        app.launch()
        signOutIfSignedIn()
        app.buttons["show-create-account"].tap()
        type("Ana", into: app.textFields["display-name"])
        type(email, into: app.textFields["email"])
        if app.buttons["Show password"].exists { app.buttons["Show password"].tapClearOfKeyboard(in: app) }
        type(password, into: app.textFields["password"])
        app.buttons["create-account"].tapClearOfKeyboard(in: app)
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 30))
    }

    private func openAccount() {
        app.tabBars.buttons["Settings"].tap()
        app.buttons["account-card"].tap()
        XCTAssertTrue(app.buttons["sign-out"].waitForExistence(timeout: 5))
    }

    private func signOutIfSignedIn() {
        guard app.tabBars.buttons["Settings"].waitForExistence(timeout: 3) else { return }
        openAccount()
        app.buttons["sign-out"].tap()
        XCTAssertTrue(app.staticTexts["sign-in-title"].waitForExistence(timeout: 5))
    }

    /// Shows the password first: the simulator's password autofill drops typed characters from a hidden password box.
    private func typePassword(_ text: String, into identifier: String, title: String) {
        let show = app.buttons["Show \(title)"]
        if show.exists { show.tapClearOfKeyboard(in: app) }
        type(text, into: app.textFields[identifier])
    }

    private func type(_ text: String, into field: XCUIElement) {
        field.tapUntilFocused()
        field.typeText(text)
    }

    private func screenshot(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }
}

private extension XCUIElement {
    func clearAndType(_ text: String) {
        let current = value as? String ?? ""
        typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + text)
    }
}
