import XCTest

/// Song artwork with the stand-in account and cloud (US-18, P7-05). `-uitest-artwork-photo` hands Choose from Photos a
/// made-up photo instead of the system picker, which runs outside the app; the checks, the crop step and the upload are
/// the app's own. That the picture reaches Storage and another iPhone is `FirebaseArtworkEmulatorTests`.
@MainActor
final class ArtworkUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func openSample(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication.signedIn()
        app.launchArguments += ["-appearance", "light"] + arguments
        app.launch()
        let card = app.buttons["song-sample-riff"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        XCTAssertTrue(app.buttons["change-photo"].waitForExistence(timeout: 10))
        return app
    }

    func testAChosenPhotoIsCroppedAndShowsOnTheSongAndTheLibraryCardThenResets() {
        let app = openSample(["-uitest-artwork-photo", "png"])
        XCTAssertFalse(app.images["artwork-photo"].exists, "a new song shows its generated art")
        ArtworkShots.take("song-screen", "artwork-before")

        app.buttons["change-photo"].tap()
        let choose = app.buttons["Choose from Photos"].firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Take Photo"].firstMatch.exists)
        XCTAssertFalse(app.buttons["Reset to Default"].firstMatch.exists, "nothing to reset yet")
        ArtworkShots.take("change-photo", "change-photo-after")
        choose.tap()

        // The square crop step.
        let use = app.buttons["crop-use-photo"]
        XCTAssertTrue(use.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Move and scale"].exists)
        XCTAssertTrue(app.staticTexts["Your photo will fill the square."].exists)
        let stage = app.descendants(matching: .any)["crop-stage"].firstMatch
        stage.pinch(withScale: 1.6, velocity: 1)
        ArtworkShots.take("artwork-crop", "artwork-crop-after")
        use.tap()

        // Shown at once on the Song screen, while it is saved.
        XCTAssertTrue(app.images["artwork-photo"].waitForExistence(timeout: 5))
        let saved = expectation(for: NSPredicate(format: "label == 'Change Photo'"), evaluatedWith: app.buttons["change-photo"])
        wait(for: [saved], timeout: 10)
        ArtworkShots.take("song-screen", "artwork-after")

        // And on the Library card.
        app.navigationBars.buttons.firstMatch.tap()
        let card = app.buttons["song-sample-riff"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.images["artwork-photo"].waitForExistence(timeout: 5))
        ArtworkShots.take("library", "artwork-after")

        // Reset to Default brings the generated art back.
        card.tap()
        app.buttons["change-photo"].tap()
        let reset = app.buttons["Reset to Default"].firstMatch
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        reset.tap()
        XCTAssertFalse(app.images["artwork-photo"].waitForExistence(timeout: 2))
    }

    func testCancelingTheCropKeepsTheOldPicture() {
        let app = openSample(["-uitest-artwork-photo", "png"])
        app.buttons["change-photo"].tap()
        app.buttons["Choose from Photos"].firstMatch.tap()
        let cancel = app.buttons["crop-cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        cancel.tap()
        XCTAssertTrue(app.buttons["change-photo"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.images["artwork-photo"].exists)
    }

    func testAnUnsupportedPictureIsRefusedNamingTheAcceptedTypes() {
        let app = openSample(["-uitest-artwork-photo", "gif"])
        app.buttons["change-photo"].tap()
        app.buttons["Choose from Photos"].firstMatch.tap()
        let alert = app.alerts["Can't use this photo"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.staticTexts["Amphion can't use this kind of picture. Choose a JPEG, PNG or HEIC photo."].exists)
        ArtworkShots.take("change-photo", "unsupported-after")
        alert.buttons["OK"].tap()
        XCTAssertFalse(app.buttons["crop-use-photo"].exists, "no crop step for a refused picture")
    }

    func testAnOversizedPhotoIsRefusedWithAMessage() {
        let app = openSample(["-uitest-artwork-photo", "large"])
        app.buttons["change-photo"].tap()
        app.buttons["Choose from Photos"].firstMatch.tap()
        let alert = app.alerts["Can't use this photo"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(
            alert.staticTexts["This photo is over 15 MB, which is too big to use. Choose a smaller photo."].exists)
        alert.buttons["OK"].tap()
    }

    func testAFailedUploadSaysSoAndKeepsTheOldPicture() {
        let app = openSample(["-uitest-artwork-photo", "png", "-uitest-artwork-upload-fails"])
        app.buttons["change-photo"].tap()
        app.buttons["Choose from Photos"].firstMatch.tap()
        let use = app.buttons["crop-use-photo"]
        XCTAssertTrue(use.waitForExistence(timeout: 10))
        use.tap()
        let alert = app.alerts["Photo not saved"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertFalse(app.images["artwork-photo"].exists, "the generated art is back")
        alert.buttons["OK"].tap()
    }
}

@MainActor
enum ArtworkShots {
    /// Saved as `<name>.png` in `SCREENSHOT_DIR`; it goes in `docs/screenshots/<view>/`.
    static func take(_ view: String, _ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let url = URL(fileURLWithPath: folder).appendingPathComponent("\(view)--\(name).png")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }
}
