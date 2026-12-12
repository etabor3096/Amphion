import XCTest

/// Sign-up, sign-out, sign-in, a wrong password and Continue with Google, against the Auth emulator (US-01, P2-02, P2-03).
/// Google's real sheet can't run against the emulator, so a stand-in Google account signs in (EmulatorGoogleAccountPicker). Start it from
/// `firebase/` with `npx firebase emulators:start --only auth --project demo-amphion`. Without it this skips, unless
/// `AMPHION_REQUIRE_AUTH_EMULATOR` is set, as CI does.
@MainActor
final class SignInUITests: XCTestCase {
    private let app = XCUIApplication()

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
        // Light, like the other sign-in screenshots.
        app.launchArguments += ["-use-auth-emulator", "-appearance", "light"]
    }

    private func launch(_ arguments: [String] = []) {
        app.launchArguments += arguments
        app.launch()
        signOutIfSignedIn()
    }

    func testANewAccountReachesTheLibraryAndSignsBackInAsTheSameAccount() {
        launch()
        let email = "player-\(UUID().uuidString.prefix(8).lowercased())@example.com"

        app.buttons["show-create-account"].tap()
        type("Ana", into: app.textFields["display-name"])
        type(email, into: app.textFields["email"])
        XCTAssertFalse(app.buttons["create-account"].isEnabled, "a password is required")
        typePassword("guitar123")
        screenshot("create-account-after")
        XCTAssertTrue(app.buttons["create-account"].isEnabled)
        app.buttons["create-account"].tapClearOfKeyboard(in: app)

        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.tabBars.buttons["Library"].isSelected)

        app.tabBars.buttons["Settings"].tap()
        XCTAssertEqual(app.staticTexts["account-email"].label, email)
        screenshot("settings-account-after")
        signOut()
        XCTAssertTrue(app.staticTexts["sign-in-title"].waitForExistence(timeout: 5))

        type(email, into: app.textFields["email"])
        typePassword("guitar124")
        app.buttons["sign-in"].tapClearOfKeyboard(in: app)
        XCTAssertTrue(app.staticTexts["auth-error"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.tabBars.firstMatch.exists, "a wrong password must not sign in")
        screenshot("wrong-password-after")

        typePassword("guitar123")
        app.buttons["sign-in"].tapClearOfKeyboard(in: app)
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertEqual(app.staticTexts["account-email"].label, email)
    }

    func testForgotPasswordSaysTheLinkWasSent() {
        launch()
        app.buttons["forgot-password"].tap()
        type("someone@example.com", into: app.textFields["email"])
        app.buttons["send-reset"].tapClearOfKeyboard(in: app)

        XCTAssertTrue(app.staticTexts["reset-sent"].waitForExistence(timeout: 30))
        screenshot("reset-sent-after")
        app.buttons["back-to-sign-in"].tap()
        XCTAssertEqual(app.staticTexts["sign-in-title"].label, "Welcome back")
    }

    func testContinueWithGoogleReachesTheLibraryAndSignsBackInAsTheSameAccount() {
        let email = "player-\(UUID().uuidString.prefix(8).lowercased())@gmail.com"
        launch(["-uitest-google-email", email])
        XCTAssertTrue(app.buttons["continue-with-google"].waitForExistence(timeout: 5))
        screenshot("google-sign-in-after")

        app.buttons["continue-with-google"].tap()
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.tabBars.buttons["Library"].isSelected)
        app.tabBars.buttons["Settings"].tap()
        XCTAssertEqual(app.staticTexts["account-email"].label, email)
        screenshot("google-settings-account-after")

        signOut()
        XCTAssertTrue(app.staticTexts["sign-in-title"].waitForExistence(timeout: 5))
        app.buttons["continue-with-google"].tap()
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertEqual(app.staticTexts["account-email"].label, email)
    }

    func testContinueWithGoogleOnCreateAccountToo() {
        let email = "player-\(UUID().uuidString.prefix(8).lowercased())@gmail.com"
        launch(["-uitest-google-email", email])
        app.buttons["show-create-account"].tap()
        XCTAssertTrue(app.buttons["continue-with-google"].waitForExistence(timeout: 5))
        screenshot("google-create-account-after")
        app.buttons["continue-with-google"].tap()
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 30))
    }

    func testClosingGooglesSheetStaysOnSignInWithoutAnError() {
        launch(["-uitest-google-cancels"])
        app.buttons["continue-with-google"].tap()

        XCTAssertTrue(app.staticTexts["sign-in-title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["auth-error"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertTrue(app.buttons["continue-with-google"].isEnabled)
        screenshot("google-canceled-after")
    }

    private func signOutIfSignedIn() {
        let settings = app.tabBars.buttons["Settings"]
        guard settings.waitForExistence(timeout: 3) else { return }
        settings.tap()
        signOut()
    }

    /// Sign out lives on Account, behind Settings' Account card (P7-06).
    private func signOut() {
        app.buttons["account-card"].tap()
        XCTAssertTrue(app.buttons["sign-out"].waitForExistence(timeout: 5))
        app.buttons["sign-out"].tap()
        XCTAssertTrue(app.staticTexts["sign-in-title"].waitForExistence(timeout: 5))
    }

    /// Shows the password first: the simulator's password autofill drops typed characters from a hidden password box.
    private func typePassword(_ text: String) {
        if app.buttons["Show password"].exists { app.buttons["Show password"].tapClearOfKeyboard(in: app) }
        type(text, into: app.textFields["password"])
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
