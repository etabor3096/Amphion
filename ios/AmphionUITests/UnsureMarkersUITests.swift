import XCTest

/// P6-02 (US-10): the "?" markers on notes and chord names, the explainer, and the Library card's "N to check", with the
/// stand-in sample song. `-uitest-unsure-chord` gives it an unsure chord as well as its three unsure guitar notes;
/// `-uitest-no-flags` makes it a song with nothing to check.
@MainActor
final class UnsureMarkersUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication.signedIn()
        app.launchArguments += ["-appearance", "light"] + arguments
        app.launch()
        return app
    }

    func testFlaggedNotesAndChordsAreMarkedAndTheCardCountMatches() {
        let app = launch(["-uitest-unsure-chord", "-uitest-reset-explainer"])
        let card = app.buttons["song-sample-riff"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let toCheck = card.descendants(matching: .any)["song-to-check"]
        XCTAssertTrue(toCheck.waitForExistence(timeout: 5))
        XCTAssertEqual(toCheck.label, "4 notes or chords to check")
        LibraryShots.take("to-check-after")

        card.tap()
        XCTAssertTrue(app.staticTexts["tab-heading"].waitForExistence(timeout: 5))
        let explainer = app.otherElements["unsure-explainer"]
        XCTAssertTrue(explainer.waitForExistence(timeout: 5), "the explainer shows the first time")
        XCTAssertEqual(
            app.staticTexts["unsure-explainer-text"].label,
            "Question mark means Amphion isn't sure about this note or chord. Check it by ear.")
        // Bar 2 has the unsure chord (Em) and an unsure note on the high E string.
        let secondBar = bar("Bar 2.")
        XCTAssertTrue(secondBar.waitForExistence(timeout: 5))
        XCTAssertTrue(secondBar.label.hasPrefix("Bar 2. Chord E minor, not sure."), secondBar.label)
        XCTAssertTrue(secondBar.label.contains("High E string, open, not sure"), secondBar.label)
        LibraryShots.take("unsure-explainer-after")

        // Closing the explainer keeps it closed, also when the song is opened again.
        app.buttons["unsure-explainer-close"].tap()
        XCTAssertFalse(explainer.waitForExistence(timeout: 2))
        XCTAssertTrue(secondBar.label.contains("not sure"), "closing the explainer keeps the markers")
        LibraryShots.take("confidence-markers-after")

        XCTAssertEqual(countUnsure(in: app), 4, "the Song screen marks as many as the card counts")
        backToLibrary(app)
        app.buttons["song-sample-riff"].tap()
        XCTAssertTrue(app.staticTexts["tab-heading"].waitForExistence(timeout: 5))
        XCTAssertFalse(explainer.waitForExistence(timeout: 2), "the explainer shows once")
        app.terminate()

        let relaunched = launch(["-uitest-unsure-chord"])
        relaunched.buttons["song-sample-riff"].tap()
        XCTAssertTrue(relaunched.staticTexts["tab-heading"].waitForExistence(timeout: 10))
        XCTAssertTrue(bar("Bar 2.", in: relaunched).waitForExistence(timeout: 5))
        XCTAssertFalse(
            relaunched.otherElements["unsure-explainer"].exists, "the explainer stays closed after a relaunch")
    }

    func testConfirmingANoteAndPickingAChordLowerTheCount() {
        let app = launch(["-uitest-unsure-chord"])
        let card = app.buttons["song-sample-riff"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertEqual(card.descendants(matching: .any)["song-to-check"].label, "4 notes or chords to check")
        card.tap()
        XCTAssertTrue(app.staticTexts["tab-heading"].waitForExistence(timeout: 5))
        let row = app.otherElements["tab-row-0"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let secondBar = bar("Bar 2.")
        XCTAssertTrue(secondBar.waitForExistence(timeout: 5))

        // Bar 2's unsure note: the high E string (the first), halfway through the bar, which is the row's second half.
        row.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 22 + (row.frame.width - 22) * 0.75, dy: 38 + 24 * 0.5))
            .press(forDuration: 0.8)
        let confirm = app.buttons["confirm-note"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "the held note is the unsure one")
        confirm.tap()
        XCTAssertFalse(confirm.waitForExistence(timeout: 2), "a confirmed note loses its ?")
        app.buttons["note-editor-done"].tap()
        XCTAssertFalse(secondBar.label.contains("High E string, open, not sure"), secondBar.label)

        // Picking the same chord confirms it.
        row.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 22 + (row.frame.width - 22) / 2, dy: 24))
            .press(forDuration: 0.8)
        let same = app.buttons["chord-option-Em"]
        XCTAssertTrue(same.waitForExistence(timeout: 5))
        same.tap()
        XCTAssertFalse(app.staticTexts["chord-picker-summary"].waitForExistence(timeout: 2))
        XCTAssertTrue(secondBar.label.hasPrefix("Bar 2. Chord E minor. "), secondBar.label)
        XCTAssertEqual(countUnsure(in: app), 2)

        backToLibrary(app)
        let toCheck = app.buttons["song-sample-riff"].descendants(matching: .any)["song-to-check"]
        XCTAssertTrue(toCheck.waitForExistence(timeout: 5))
        XCTAssertEqual(toCheck.label, "2 notes or chords to check")
    }

    func testASongWithNothingToCheckHasNoMarkersAndNoCount() {
        let app = launch(["-uitest-no-flags", "-uitest-reset-explainer"])
        let card = app.buttons["song-sample-riff"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(card.staticTexts["song-details"].exists)
        XCTAssertFalse(card.descendants(matching: .any)["song-to-check"].exists, "no count on the card")
        LibraryShots.take("to-check-none-after")

        card.tap()
        XCTAssertTrue(app.staticTexts["tab-heading"].waitForExistence(timeout: 5))
        XCTAssertTrue(bar("Bar 1.").waitForExistence(timeout: 5))
        XCTAssertFalse(app.otherElements["unsure-explainer"].exists, "no explainer without markers")
        XCTAssertEqual(countUnsure(in: app), 0, "no markers")
    }

    /// Counts the notes and chords VoiceOver reads as "not sure", across every bar of the guitar and bass tabs. The rows
    /// are made as they scroll into view, so this scrolls through each tab. Chord names show over both tabs, so they are
    /// counted once, from the guitar tab.
    private func countUnsure(in app: XCUIApplication) -> Int {
        var total = 0
        for instrument in ["Guitar", "Bass"] {
            app.buttons[instrument].tap()
            var labels: [String: String] = [:]
            for _ in 0..<5 {
                let bars = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Bar '"))
                for element in bars.allElementsBoundByIndex {
                    let label = element.label
                    guard let end = label.firstIndex(of: ".") else { continue }
                    labels[String(label[..<end])] = label
                }
                app.swipeUp()
            }
            for label in labels.values {
                for part in label.components(separatedBy: ". ") where part.contains("not sure") {
                    let isChord = part.hasPrefix("Chord ")
                    if isChord && instrument == "Bass" { continue }
                    total += isChord ? 1 : part.components(separatedBy: "not sure").count - 1
                }
            }
            for _ in 0..<5 { app.swipeDown() }
        }
        app.buttons["Guitar"].tap()
        return total
    }

    private func bar(_ prefix: String, in app: XCUIApplication? = nil) -> XCUIElement {
        (app ?? XCUIApplication()).descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func backToLibrary(_ app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["song-sample-riff"].waitForExistence(timeout: 5))
    }
}
