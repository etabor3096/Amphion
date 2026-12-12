import XCTest

/// Settings > About opens the Terms of Use and the Privacy Policy, both marked draft and scrollable (P2-05, RC-16).
@MainActor
final class LegalUITests: XCTestCase {
    private let app = XCUIApplication.signedIn()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchArguments += ["-appearance", "light"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Settings"].tap()
    }

    func testTermsAndPrivacyOpenFromSettingsScrollAndAreMarkedDraft() {
        let termsRow = app.buttons["legal-row-terms"]
        scrollUntilHittable(termsRow)
        LegalShots.take("settings-about-after")
        termsRow.tap()

        XCTAssertTrue(app.staticTexts["legal-draft"].waitForExistence(timeout: 5)
            || app.otherElements["legal-draft"].exists)
        XCTAssertTrue(app.staticTexts["Terms of Use"].exists)
        let rights = app.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", "You must have the right to use any audio")).firstMatch
        XCTAssertTrue(rights.exists)
        LegalShots.take("terms-after")
        let last = app.staticTexts["Your account"]
        scrollUntilHittable(last)
        XCTAssertTrue(last.isHittable, "the Terms scroll to their last section")

        app.navigationBars.buttons.firstMatch.tap()
        let privacyRow = app.buttons["legal-row-privacy"]
        scrollUntilHittable(privacyRow)
        privacyRow.tap()
        XCTAssertTrue(app.staticTexts["Privacy Policy"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Draft:'")).firstMatch.exists)
        LegalShots.take("privacy-after")
        let mic = app.staticTexts["Your microphone"]
        scrollUntilHittable(mic)
        XCTAssertTrue(mic.isHittable, "the Privacy Policy scrolls to its last section")
    }

    private func scrollUntilHittable(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(element) never appeared")
        for _ in 0..<6 where !element.isHittable {
            app.swipeUp()
        }
    }
}

enum LegalShots {
    static func take(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }
}
