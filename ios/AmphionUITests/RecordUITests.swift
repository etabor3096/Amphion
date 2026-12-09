import XCTest

/// Drives the real Record screen (P3-02): the permission prompt, recording, stopping, replay and leaving.
///
/// The simulator can't be counted on to have microphone input (a hosted CI runner has none, and a headless simulator
/// on a Mac may not reach the Mac's), so these tests launch the app with `-uitest-fake-recorder`. It stands in for the
/// microphone only. The permission prompt, the screens and the local audio store are real. Recording with the real
/// microphone is checked by hand on an iPhone.
@MainActor
final class RecordUITests: XCTestCase {
    private let app = XCUIApplication.signedIn()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() async throws {
        continueAfterFailure = false
        // Back to "never asked", so the explainer and the system prompt show every time. This also quits the app.
        app.resetAuthorizationStatus(for: .microphone)
        app.launchArguments += ["-uitest-fake-recorder"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Add Song"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Add Song"].tap()
    }

    func testFirstUseExplainsThenNotNowGoesBack() {
        app.buttons["record-with-mic"].tap()
        XCTAssertEqual(heading(), "Record only when you choose")
        snap("record-permission-explainer")
        app.buttons["not-now"].tap()
        XCTAssertTrue(app.buttons["record-with-mic"].waitForExistence(timeout: 5))
    }

    func testDenyingPermissionShowsHowToTurnItOnInSettings() {
        app.buttons["record-with-mic"].tap()
        app.buttons["allow-microphone"].tap()
        answerSystemPrompt(allow: false)

        XCTAssertEqual(heading(), "Microphone is off")
        XCTAssertTrue(app.buttons["open-settings"].exists)
        XCTAssertFalse(app.buttons["record-button"].exists, "Nothing can record without permission")
        snap("record-microphone-off")
        app.buttons["back"].tap()
        XCTAssertTrue(app.buttons["record-with-mic"].waitForExistence(timeout: 5))
    }

    func testStartStopReplayAndKeep() throws {
        try startRecording()
        XCTAssertEqual(heading(), "Listening…")
        snap("record-listening")
        waitFor(timerAtLeast: 2)

        app.buttons["record-button"].tap()
        XCTAssertTrue(app.buttons["use-recording"].waitForExistence(timeout: 10))
        XCTAssertEqual(heading(), "Recording done")
        // The card combines its texts into one element, which can also carry the identifier.
        let length = app.descendants(matching: .any).matching(identifier: "recording-length").firstMatch
        XCTAssertTrue(length.waitForExistence(timeout: 5))
        let saved = length.label.split(separator: " ").last.map(String.init) ?? ""
        let parts = saved.split(separator: ":").compactMap { Int($0) }
        XCTAssertEqual(parts.count, 2, "No length in \(length.label)")
        let seconds = parts.count == 2 ? parts[0] * 60 + parts[1] : 0
        XCTAssertTrue((2...30).contains(seconds), "The saved length should be what was recorded, a few seconds: \(saved)")
        snap("record-done")

        app.buttons["use-recording"].tap()
        XCTAssertTrue(app.staticTexts["review-heading"].waitForExistence(timeout: 5), "Using a recording opens Review")
    }

    /// Needs audio output, which a simulator without a sound device (a hosted CI runner, a headless simulator) lacks.
    func testReplayPlaysAndPauses() throws {
        try startRecording()
        waitFor(timerAtLeast: 1)
        app.buttons["record-button"].tap()
        XCTAssertTrue(app.buttons["use-recording"].waitForExistence(timeout: 10))

        let replay = app.buttons["replay-button"]
        XCTAssertEqual(replay.label, "Play recording")
        replay.tap()
        guard app.buttons["Pause recording"].waitForExistence(timeout: 3) else {
            throw XCTSkip("This simulator can't play audio, so replay can't be checked here.")
        }
        replay.tap()
        XCTAssertTrue(app.buttons["Play recording"].waitForExistence(timeout: 5), "Replay did not pause")
    }

    func testRecordAgainAndCancel() throws {
        try startRecording()
        waitFor(timerAtLeast: 1)
        app.buttons["record-button"].tap()
        XCTAssertTrue(app.buttons["use-recording"].waitForExistence(timeout: 10))

        app.buttons["record-again"].tap()
        XCTAssertTrue(app.buttons["record-button"].waitForExistence(timeout: 5))
        XCTAssertEqual(heading(), "Ready to record")

        app.buttons["record-button"].tap()
        XCTAssertEqual(heading(), "Listening…")
        app.buttons["cancel-recording"].tap()
        XCTAssertTrue(app.buttons["Discard"].waitForExistence(timeout: 5))
        snap("record-discard-confirmation")
        app.buttons["Discard"].tap()
        XCTAssertTrue(app.buttons["record-with-mic"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["review-heading"].exists, "A discarded recording is not kept")
    }

    /// Recording stops if the app goes to the background (RC-05).
    func testGoingToTheHomeScreenStopsTheRecording() throws {
        try startRecording()
        waitFor(timerAtLeast: 2)

        XCUIDevice.shared.press(.home)
        app.activate()

        let notice = app.staticTexts["record-notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertEqual(notice.label, "Recording stopped because you left this screen.")
        XCTAssertTrue(app.buttons["use-recording"].exists, "What was recorded is kept")
        snap("record-stopped-in-background")
    }

    /// The tab bar stays on screen while recording, so switching tabs also ends it.
    func testSwitchingTabsStopsTheRecording() throws {
        try startRecording()
        waitFor(timerAtLeast: 1)

        app.tabBars.buttons["Library"].tap()
        app.tabBars.buttons["Add Song"].tap()

        XCTAssertTrue(app.staticTexts["record-notice"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["use-recording"].exists)
    }

    // MARK: Review (P3-04)

    func testReviewNeedsANameBeforeMakeTab() throws {
        try recordAndOpenReview()
        let make = app.buttons["make-tab"]
        XCTAssertFalse(make.isEnabled, "Make Tab is off until the song has a name")
        XCTAssertTrue(app.textFields["artist-name"].exists, "Artist is there but optional")
        snap("review-empty")

        let name = app.textFields["song-name"]
        name.tap()
        name.typeText("   ")
        XCTAssertFalse(make.isEnabled, "Spaces are not a name")
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "Sunday morning idea")
        XCTAssertTrue(make.isEnabled)
        snap("review-named")

        make.tap()
        // Make Tab goes to the Library, where the song is Processing while its audio uploads (P3-05).
        XCTAssertTrue(app.tabBars.buttons["Library"].isSelected)
        let status = app.staticTexts.matching(identifier: "song-status").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(status.label.hasPrefix("Processing"))
        XCTAssertTrue(app.staticTexts["Sunday morning idea"].exists)
        snap("library-processing")
    }

    /// A dropped connection shows Retry, never a stuck upload, and Retry sends the kept copy (P3-05).
    func testAFailedUploadOffersRetry() throws {
        app.terminate()
        app.launchArguments += ["-uitest-upload-fails"]
        app.launch()
        app.tabBars.buttons["Add Song"].tap()
        try recordAndOpenReview()
        let name = app.textFields["song-name"]
        name.tap()
        name.typeText("Riff")
        app.buttons["make-tab"].tap()

        let retry = app.buttons["retry-upload"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["upload-failed"].label.contains("safe on this iPhone"))
        snap("library-upload-failed")
        retry.tap()
        XCTAssertFalse(retry.waitForExistence(timeout: 1))
        let done = expectation(
            for: NSPredicate(format: "exists == false"), evaluatedWith: app.descendants(matching: .any)["upload-progress"])
        wait(for: [done], timeout: 10)
        XCTAssertFalse(app.buttons["retry-upload"].exists)
    }

    /// P4-04: a song the service fails shows Failed with Retry, and Retry sends it again from the phone.
    func testASongThatFailsProcessingOffersRetry() throws {
        app.terminate()
        app.launchArguments += ["-uitest-processing-fails"]
        app.launch()
        app.tabBars.buttons["Add Song"].tap()
        try recordAndOpenReview()
        let name = app.textFields["song-name"]
        name.tap()
        name.typeText("Riff")
        app.buttons["make-tab"].tap()

        let failed = app.staticTexts["processing-failed"]
        XCTAssertTrue(failed.waitForExistence(timeout: 10))
        XCTAssertEqual(failed.label, "Couldn't process this song")
        // The new song is listed first; the debug sample song has a status line too.
        let status = app.staticTexts.matching(identifier: "song-status").firstMatch
        XCTAssertTrue(status.label.hasPrefix("Failed"), status.label)
        snap("library-processing-failed")

        app.buttons["retry-processing"].tap()
        let processing = expectation(
            for: NSPredicate(format: "label BEGINSWITH 'Processing'"), evaluatedWith: status)
        wait(for: [processing], timeout: 10)
        XCTAssertFalse(app.staticTexts["processing-failed"].exists)
        let sent = expectation(
            for: NSPredicate(format: "exists == false"), evaluatedWith: app.descendants(matching: .any)["upload-progress"])
        wait(for: [sent], timeout: 10)
        snap("library-processing-retried")
    }

    /// P4-04: a failed song whose audio is no longer on the phone can't be retried; it can be deleted, after asking.
    func testAFailedSongWithoutItsAudioOffersDelete() throws {
        app.terminate()
        app.launchArguments += ["-uitest-failed-song-without-audio"]
        app.launch()
        let card = app.descendants(matching: .any)["song-failed-without-audio"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let delete = app.buttons["delete-failed-song"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["retry-processing"].exists)
        snap("library-failed-without-audio")

        delete.tap()
        let confirm = app.buttons.matching(identifier: "confirm-delete-song").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "A song is not deleted without asking")
        snap("delete-song-dialog")
        confirm.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: card)
        wait(for: [gone], timeout: 5)
    }

    func testCancelOnReviewDiscardsTheRecording() throws {
        try recordAndOpenReview()
        app.buttons["cancel-review"].tap()
        XCTAssertTrue(app.buttons["Discard"].waitForExistence(timeout: 5), "A recording is not discarded without asking")
        app.buttons["Discard"].tap()
        XCTAssertTrue(app.buttons["record-with-mic"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["review-heading"].exists)
    }

    func testAddSongShowsRecordingTips() {
        let tips = app.descendants(matching: .any).matching(identifier: "recording-tips").firstMatch
        XCTAssertTrue(tips.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Get close to the speaker."].exists)
        XCTAssertTrue(app.staticTexts["Keep the room quiet."].exists)
        XCTAssertTrue(app.staticTexts["Avoid talking while recording."].exists)
        snap("add-song-tips")
    }

    private func recordAndOpenReview() throws {
        try startRecording()
        waitFor(timerAtLeast: 1)
        app.buttons["record-button"].tap()
        XCTAssertTrue(app.buttons["use-recording"].waitForExistence(timeout: 10))
        app.buttons["use-recording"].tap()
        XCTAssertTrue(app.staticTexts["review-heading"].waitForExistence(timeout: 5))
    }

    // MARK: Helpers

    /// Opens Record, allows the microphone, and taps Record. Skips if this simulator can't record.
    private func startRecording() throws {
        app.buttons["record-with-mic"].tap()
        app.buttons["allow-microphone"].tap()
        answerSystemPrompt(allow: true)
        let record = app.buttons["record-button"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        XCTAssertEqual(heading(), "Ready to record")
        snap("record-ready")
        // On a slow CI runner the first tap can be lost while the screen settles, so tap again (up to three times)
        // until recording starts.
        // A query, not an expectation: XCTest allows waiting on an expectation only once.
        let listening = app.staticTexts
            .matching(NSPredicate(format: "identifier == %@ AND label == %@", "record-heading", "Listening…")).firstMatch
        let failed = app.buttons["try-again"]
        for _ in 0..<3 {
            record.tap()
            if failed.waitForExistence(timeout: 2) {
                throw XCTSkip("This simulator can't record: \(app.staticTexts["record-failed-message"].label)")
            }
            if listening.waitForExistence(timeout: 3) { break }
            if heading() != "Ready to record" { break }
        }
        XCTAssertEqual(heading(), "Listening…")
    }

    private func answerSystemPrompt(allow: Bool) {
        // The wording and the apostrophe differ between iOS versions.
        let labels = allow ? ["Allow", "OK"] : ["Don’t Allow", "Don't Allow"]
        let alert = springboard.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "The microphone prompt never appeared")
        for label in labels {
            let button = alert.buttons[label].firstMatch
            if button.exists { return button.tap() }
        }
        XCTFail("The prompt has no \(labels) button: \(alert.debugDescription)")
    }

    private func heading() -> String {
        let element = app.staticTexts["record-heading"]
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        return element.label
    }

    /// Waits until the on-screen timer shows at least `seconds`.
    private func waitFor(timerAtLeast seconds: Int) {
        // The timer is one accessibility element with a value, so it is not a plain static text.
        let timer = app.descendants(matching: .any).matching(identifier: "record-timer").firstMatch
        let deadline = Date().addingTimeInterval(Double(seconds) + 10)
        while Date() < deadline {
            let shown = (timer.value as? String)?.split(separator: " ").first.map(String.init) ?? "0:00"
            let parts = shown.split(separator: ":").compactMap { Int($0) }
            if parts.count == 2, parts[0] * 60 + parts[1] >= seconds { return }
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTFail("The timer never reached \(seconds) s")
    }

    /// Saves the screen when SCREENSHOT_DIR is set (see ios/README.md), and always attaches it to the test result.
    private func snap(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? screenshot.pngRepresentation.write(to: URL(filePath: folder).appending(path: "\(name)-after.png"))
        }
    }
}
