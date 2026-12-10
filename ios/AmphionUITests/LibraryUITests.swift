import XCTest

/// The Library's cards and empty state with the stand-in account and cloud (P7-01). The live list against the emulators
/// is `LibraryEmulatorUITests`.
@MainActor
final class LibraryUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testANewUserSeesTheEmptyLibraryAndCanAddASong() {
        let app = XCUIApplication.signedIn()
        app.launchArguments += ["-uitest-empty-library", "-appearance", "light"]
        app.launch()

        XCTAssertTrue(app.otherElements["empty-library"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["No songs yet"].exists)
        LibraryShots.take("empty-library-after")
        app.buttons["empty-upload"].tap()
        XCTAssertTrue(app.tabBars.buttons["Add Song"].isSelected)
    }

    func testAReadyCardShowsItsDateLengthKeyAndTempoAndOpens() {
        let app = XCUIApplication.signedIn()
        app.launchArguments += ["-appearance", "light"]
        app.launch()

        let card = app.buttons["song-sample-riff"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertFalse(app.otherElements["empty-library"].exists)
        let status = card.staticTexts["song-status"]
        XCTAssertTrue(status.label.hasPrefix("Ready · "), status.label)
        XCTAssertTrue(status.label.hasSuffix(" · 0:22"), status.label)
        XCTAssertEqual(card.staticTexts["song-details"].label, "Key G major, Tempo 96 BPM")
        LibraryShots.take("library-ready-after")

        card.tap()
        XCTAssertTrue(app.staticTexts["song-title"].waitForExistence(timeout: 10))
    }
}

@MainActor
enum LibraryShots {
    static func take(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }
}
