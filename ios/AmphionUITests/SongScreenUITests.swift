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

    private func snap(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let url = URL(fileURLWithPath: folder).appending(path: "\(name)-after.png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }
}
