import XCTest

final class SongScreenUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication.signedIn()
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
        app.launchArguments += ["-uitest-no-bass"]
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
        app.launchArguments += ["-uitest-no-key"]
        app.launch()
        openSample()
        XCTAssertEqual(app.buttons["detail-key"].label, "Key: Unknown")
        app.buttons["detail-key"].tap()
        snap("song-screen-unknown-key")
    }

    /// #184: while playing, the tab moves a little at a time with the song, not a whole row at once. Skips on a machine
    /// with no audio output, where the player's clock does not move.
    func testTheTabScrollsSmoothlyWithThePlayhead() throws {
        openSample()
        let play = app.buttons["play-song"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: play)], timeout: 10)
        play.tap()
        let elapsed = app.staticTexts["elapsed-time"]
        let moving = expectation(for: NSPredicate(format: "label >= '0:02'"), evaluatedWith: elapsed)
        guard XCTWaiter().wait(for: [moving], timeout: 10) == .completed else {
            throw XCTSkip("This simulator has no audio output")
        }
        let row = app.descendants(matching: .any)["tab-row-2"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let rowStep = row.frame.height + 18
        // Each sample is timed: on a slow machine reading a position can take a second or more.
        var samples: [(time: Date, y: CGFloat)] = []
        for _ in 0..<12 {
            samples.append((Date(), row.frame.minY))
            Thread.sleep(forTimeInterval: 0.3)
        }
        let positions = samples.map(\.y)
        let moves = zip(samples, samples.dropFirst()).map { (y: $0.y - $1.y, seconds: $1.time.timeIntervalSince($0.time)) }
        XCTAssertTrue(moves.allSatisfy { $0.y >= -1 }, "The tab only moves up while playing: \(positions)")
        XCTAssertGreaterThanOrEqual(moves.filter { $0.y > 0.5 }.count, 6, "It keeps moving: \(positions)")
        // The song crosses a row in about five seconds, so the tab moves about a row in that time. The old tab moved a
        // whole row in a third of a second. Allow up to a row per two seconds, and never half a row at once in a short gap.
        for move in moves {
            let allowed = max(rowStep / 2, rowStep / 2 * move.seconds)
            XCTAssertLessThan(move.y, allowed, "No jump of a whole row: \(moves) from \(positions)")
        }
    }

    /// Skips on a machine with no audio output, where the player's clock does not move.
    func testPlayingMovesTheSongAndFollowsIt() throws {
        openSample()
        let play = app.buttons["play-song"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: play)], timeout: 10)
        play.tap()
        let elapsed = app.staticTexts["elapsed-time"]
        let moving = expectation(for: NSPredicate(format: "label != '0:00'"), evaluatedWith: elapsed)
        guard XCTWaiter().wait(for: [moving], timeout: 8) == .completed else {
            throw XCTSkip("This simulator has no audio output")
        }
        XCTAssertEqual(play.label, "Pause song")
        snap("song-screen-playing")

        app.swipeDown()
        app.swipeUp()
        let back = app.buttons["back-to-playhead"]
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Scrolling by hand pauses following")
        snap("song-screen-back-to-playhead")
        back.tap()
        XCTAssertFalse(back.waitForExistence(timeout: 1))

        // By ten seconds the playhead is rows further down, and the tab has scrolled to keep it on screen.
        let later = expectation(for: NSPredicate(format: "label >= '0:11'"), evaluatedWith: elapsed)
        wait(for: [later], timeout: 20)
        let followed = app.descendants(matching: .any)["tab-row-2"].firstMatch
        XCTAssertTrue(followed.isHittable, "Auto-follow: \(followed.frame) at \(elapsed.label), window \(app.windows.firstMatch.frame)")
        snap("song-screen-following")

        tap(play, until: "Play song")
        let paused = elapsed.label
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(elapsed.label, paused, "Nothing but the player moves song time")
    }

    func testTappingABarPlaysFromThereAndTheSliderMovesTheSong() throws {
        openSample()
        let play = app.buttons["play-song"]
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: play)], timeout: 10)
        let elapsed = app.staticTexts["elapsed-time"]

        // The right-hand bar of the first row starts at 2.75 s.
        app.descendants(matching: .any)["tab-row-0"].firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.6)).tap()
        XCTAssertEqual(play.label, "Pause song", "A tap starts playing")
        XCTAssertGreaterThanOrEqual(elapsed.label, "0:02")
        play.tap()

        app.sliders["song-position"].adjust(toNormalizedSliderPosition: 0.8)
        // Dragging a slider lands only roughly where asked, so this checks it moved well forward, not the exact second.
        XCTAssertGreaterThanOrEqual(elapsed.label, "0:10")
        XCTAssertEqual(play.label, "Play song", "A paused song stays paused after scrubbing")
        snap("song-screen-scrubbed")
    }

    func testTheSongCanBeSlowedDown() throws {
        openSample()
        let speed = app.buttons["speed-menu"]
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: speed)], timeout: 10)
        XCTAssertEqual(speed.value as? String, "100%")
        speed.tap()
        snap("song-screen-speed-menu")
        app.buttons["50%"].tap()

        XCTAssertEqual(speed.value as? String, "50%")
        snap("song-screen-half-speed")
    }

    func testSettingAndClearingALoop() throws {
        openSample()
        let loop = app.buttons["ab-loop"]
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: loop)], timeout: 10)
        XCTAssertEqual(loop.label, "Set loop start (A) at the current bar")
        loop.tap()
        XCTAssertEqual(loop.label, "Set loop end (B) at the current bar")
        Thread.sleep(forTimeInterval: 1)
        snap("song-screen-loop-start")
        loop.tap()
        XCTAssertEqual(loop.label, "Clear loop")
        // Let the button finish changing before the picture.
        Thread.sleep(forTimeInterval: 1)
        snap("song-screen-loop")
        loop.tap()
        XCTAssertEqual(loop.label, "Set loop start (A) at the current bar")
    }

    func testASongWhoseAudioIsNotOnThisPhone() throws {
        app.terminate()
        app.launchArguments += ["-uitest-missing-audio"]
        app.launch()
        openSample()

        XCTAssertTrue(app.staticTexts["no-audio-message"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["play-song"].isEnabled)
        XCTAssertEqual(app.staticTexts["tab-heading"].label, "Guitar tab", "The tab still shows")
        snap("song-screen-no-audio")
    }

    func testTheSoundDelaySetting() {
        app.tabBars.buttons["Settings"].tap()
        let slider = app.sliders["sound-delay"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 0.75)
        XCTAssertNotEqual(slider.value as? String, "0 ms")
        snap("settings-sound-delay")
        slider.adjust(toNormalizedSliderPosition: 0.5)
    }

    private func chooseDefault(_ instrument: String) {
        app.tabBars.buttons["Settings"].tap()
        let choice = app.segmentedControls["default-instrument"].buttons[instrument]
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
    }

    /// Taps until the button shows `label`. On a slow CI runner a tap can be lost while the tab is animating.
    private func tap(_ button: XCUIElement, until label: String) {
        for _ in 0..<3 {
            button.tap()
            let changed = expectation(for: NSPredicate(format: "label == %@", label), evaluatedWith: button)
            if XCTWaiter().wait(for: [changed], timeout: 3) == .completed { return }
        }
        XCTAssertEqual(button.label, label)
    }

    /// Press and hold on the tab opens the note editor; each change shows on the tab at once (US-11).
    func testHoldingTheTabEditsANote() {
        openSample()
        let row = app.otherElements["tab-row-0"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let firstBar = bar(startingWith: "Bar 1.")
        XCTAssertTrue(firstBar.waitForExistence(timeout: 5))
        let before = firstBar.label

        // On the G string, early in bar 1: an existing note opens, an empty spot gets a new open-string note.
        row.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: row.frame.width * 0.14, dy: 38 + 24 * 2.5))
            .press(forDuration: 0.8)
        let summary = app.staticTexts["note-editor-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        let fret = app.staticTexts["fret-value"]
        let start = Int(fret.label.replacingOccurrences(of: "Fret ", with: "")) ?? -1
        XCTAssertGreaterThanOrEqual(start, 0)
        snap("song-screen-note-editor")

        app.buttons["fret-higher"].tap()
        XCTAssertEqual(fret.label, "Fret \(start + 1)")
        XCTAssertNotEqual(firstBar.label, before, "the tab shows the edit while the editor is open")

        app.buttons["delete-note"].tap()
        XCTAssertFalse(summary.waitForExistence(timeout: 2), "deleting closes the editor")
    }

    func testHoldingAChordNamePicksANewChord() {
        openSample()
        let row = app.otherElements["tab-row-0"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let secondBar = bar(startingWith: "Bar 2.")
        XCTAssertTrue(secondBar.waitForExistence(timeout: 5))
        XCTAssertTrue(secondBar.label.hasPrefix("Bar 2. Chord E minor."), secondBar.label)
        let play = app.buttons["play-song"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: play)], timeout: 10)
        snap("song-screen-chord-changed", "before")

        // Bar 2 starts halfway across the row, with its chord name (Em) above the strings.
        row.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 22 + (row.frame.width - 22) / 2, dy: 24))
            .press(forDuration: 0.8)
        let summary = app.staticTexts["chord-picker-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertEqual(summary.label, "Now: E minor")
        XCTAssertEqual(play.label, "Play song", "holding a chord doesn't start the song")
        XCTAssertTrue(app.buttons["chord-option-Em"].isSelected)
        snap("song-screen-chord-picker")

        app.buttons["chord-option-Am"].tap()
        XCTAssertFalse(summary.waitForExistence(timeout: 2), "picking a chord closes the picker")
        XCTAssertTrue(secondBar.label.hasPrefix("Bar 2. Chord A minor."), secondBar.label)
        snap("song-screen-chord-changed")
    }

    /// P6-05: Undo takes edits back newest first and is off when there are none. An edit is still there when the song
    /// is closed and opened again, and in the same session it can still be undone.
    func testUndoTakesEditsBackAndEditsStayWhenTheSongIsReopened() {
        openSample()
        let undo = app.buttons["undo-edit"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertFalse(undo.isEnabled, "nothing to undo yet")
        let secondBar = bar(startingWith: "Bar 2.")
        XCTAssertTrue(secondBar.waitForExistence(timeout: 5))
        XCTAssertTrue(secondBar.label.hasPrefix("Bar 2. Chord E minor."), secondBar.label)
        snap("song-screen-undo", "before")

        pickChord("Am")
        pickChord("C")
        XCTAssertTrue(secondBar.label.hasPrefix("Bar 2. Chord C."), secondBar.label)
        XCTAssertTrue(undo.isEnabled)
        snap("song-screen-undo")

        undo.tap()
        XCTAssertTrue(secondBar.label.hasPrefix("Bar 2. Chord A minor."), secondBar.label)
        undo.tap()
        XCTAssertTrue(secondBar.label.hasPrefix("Bar 2. Chord E minor."), secondBar.label)
        XCTAssertFalse(undo.isEnabled)

        pickChord("Am")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        openSample()
        let reopened = bar(startingWith: "Bar 2.")
        XCTAssertTrue(reopened.waitForExistence(timeout: 5))
        XCTAssertTrue(reopened.label.hasPrefix("Bar 2. Chord A minor."), "the edit was saved: \(reopened.label)")
        XCTAssertTrue(app.buttons["undo-edit"].isEnabled, "Undo lasts for the session")
        app.buttons["undo-edit"].tap()
        XCTAssertTrue(reopened.label.hasPrefix("Bar 2. Chord E minor."), reopened.label)
    }

    func testTappingAChordNameShowsItsDiagramAndCanChangeIt() {
        openSample()
        let row = app.otherElements["tab-row-0"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let play = app.buttons["play-song"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: play)], timeout: 10)

        // Bar 2's chord name (Em), halfway across the row above the strings.
        row.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 22 + (row.frame.width - 22) / 2, dy: 24))
            .tap()
        let diagram = app.images["chord-diagram"]
        XCTAssertTrue(diagram.waitForExistence(timeout: 5))
        XCTAssertEqual(diagram.label, "E minor, open position", "VoiceOver reads the diagram's text alternative")
        XCTAssertEqual(play.label, "Play song", "tapping a chord name doesn't start the song")
        XCTAssertTrue(app.buttons["chord-play-from-here"].exists)
        snap("song-screen-chord-diagram")

        app.buttons["chord-change"].tap()
        let summary = app.staticTexts["chord-picker-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "Change chord opens the picker")
        XCTAssertEqual(summary.label, "Now: E minor")
        app.buttons["chord-picker-cancel"].tap()
        XCTAssertFalse(summary.waitForExistence(timeout: 2))

        // Bass shows where the chord's root note is.
        app.segmentedControls["instrument-picker"].buttons["Bass"].tap()
        let bassRow = app.otherElements["tab-row-0"]
        XCTAssertTrue(bassRow.waitForExistence(timeout: 5))
        bassRow.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 22 + (bassRow.frame.width - 22) / 2, dy: 24))
            .tap()
        XCTAssertTrue(diagram.waitForExistence(timeout: 5))
        XCTAssertEqual(diagram.label, "E minor, bass note E: E string open, or D string fret 2")
        snap("song-screen-chord-diagram-bass")
        app.buttons["chord-diagram-close"].tap()
        XCTAssertFalse(diagram.waitForExistence(timeout: 2))
    }

    /// Holds bar 2's chord name and picks `name`.
    private func pickChord(_ name: String) {
        let row = app.otherElements["tab-row-0"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 22 + (row.frame.width - 22) / 2, dy: 24))
            .press(forDuration: 0.8)
        let option = app.buttons["chord-option-\(name)"]
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.tap()
        XCTAssertFalse(app.staticTexts["chord-picker-summary"].waitForExistence(timeout: 2))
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

    private func snap(_ name: String, _ moment: String = "after") {
        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let url = URL(fileURLWithPath: folder).appending(path: "\(name)-\(moment).png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }
}
