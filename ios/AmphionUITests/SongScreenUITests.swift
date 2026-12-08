import XCTest

final class SongScreenUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }

    func testOpeningAReadySongShowsItsTab() {
        let card = app.buttons["song-sample-riff"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        snap("library-sample-song")
        card.tap()

        XCTAssertTrue(app.staticTexts["song-title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["tab-heading"].label, "Guitar tab")
        let firstBar = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Bar 1. Chord G. Beat 1: Low E string, fret 3'"))
            .firstMatch
        XCTAssertTrue(firstBar.waitForExistence(timeout: 5), "VoiceOver reads the tab bar by bar")
        snap("song-screen-tab")
        app.swipeUp()
        snap("song-screen-tab-scrolled")
    }

    func testSwitchingInstrumentChangesTheTab() {
        openSample()
        app.segmentedControls["instrument-picker"].buttons["Bass"].tap()

        XCTAssertEqual(app.staticTexts["tab-heading"].label, "Bass tab")
        XCTAssertTrue(bar(startingWith: "Bar 1. Chord G. Beat 1: E string, fret 3").waitForExistence(timeout: 5))
        snap("song-screen-bass")
    }

    func testASongWithNoBassSaysSo() {
        app.terminate()
        app.launchArguments = ["-uitest-no-bass"]
        app.launch()
        openSample()
        app.segmentedControls["instrument-picker"].buttons["Bass"].tap()

        XCTAssertEqual(app.staticTexts["missing-part-title"].label, "No bass part found")
        XCTAssertFalse(bar(startingWith: "Bar 1.").exists, "No empty tab")
        snap("song-screen-no-bass")
    }

    func testTheDefaultInstrumentIsRemembered() {
        chooseDefault("Bass")
        snap("settings-default-instrument")
        app.terminate()
        app.launch()
        openSample()
        XCTAssertEqual(app.staticTexts["tab-heading"].label, "Bass tab")
        app.terminate()
        app.launch()
        chooseDefault("Guitar")
    }

    func testKeyTempoAndTuningAreShownAndExplained() {
        openSample()
        XCTAssertEqual(app.buttons["detail-key"].label, "Key: G major")
        XCTAssertEqual(app.buttons["detail-tempo"].label, "Tempo: 96 BPM")
        XCTAssertEqual(app.buttons["detail-tuning"].label, "Tuning: Standard")

        app.buttons["detail-tempo"].tap()
        XCTAssertEqual(
            app.staticTexts["detail-explanation"].label, "BPM means beats per minute, or how fast the song is.")
        snap("song-screen-details")
        app.buttons["close-explanation"].tap()
        XCTAssertFalse(app.staticTexts["detail-explanation"].exists)
    }

    func testAMissingKeyIsUnknown() {
        app.terminate()
        app.launchArguments = ["-uitest-no-key"]
        app.launch()
        openSample()
        XCTAssertEqual(app.buttons["detail-key"].label, "Key: Unknown")
        app.buttons["detail-key"].tap()
        snap("song-screen-unknown-key")
    }

    private func chooseDefault(_ instrument: String) {
        app.tabBars.buttons["Settings"].tap()
        let choice = app.segmentedControls["default-instrument"].buttons[instrument]
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
    }

    private func openSample() {
        let card = app.buttons["song-sample-riff"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        XCTAssertTrue(app.staticTexts["tab-heading"].waitForExistence(timeout: 5))
    }

    private func bar(startingWith text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    private func snap(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let url = URL(fileURLWithPath: folder).appending(path: "\(name)-after.png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }
}
