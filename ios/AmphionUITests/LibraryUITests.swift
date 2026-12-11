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

    /// P7-02 (US-03): the More menu renames a song and deletes it, only after asking. That a rename lasts after a
    /// relaunch, and what a delete removes from the cloud, is checked against the emulators (`LibraryEmulatorUITests`).
    func testTheMoreMenuEditsDetailsAndDeletesAfterAsking() {
        let app = XCUIApplication.signedIn()
        app.launchArguments += ["-appearance", "light"]
        app.launch()

        let card = app.buttons["song-sample-riff"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        app.buttons["more-sample-riff"].tap()
        let edit = app.buttons["Edit details"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Delete"].exists)
        LibraryShots.take("more-menu-after")
        edit.tap()

        let name = app.textFields["edit-song-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Sample riff")
        LibraryShots.take("edit-details-after")
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 14))
        XCTAssertFalse(app.buttons["edit-details-save"].isEnabled, "a song needs a name")
        name.typeText("Morning riff")
        let artist = app.textFields["edit-artist-name"]
        artist.tap()
        artist.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20))
        app.buttons["edit-details-save"].tap()

        XCTAssertTrue(card.staticTexts["Morning riff"].waitForExistence(timeout: 5))
        XCTAssertFalse(card.staticTexts["Debug builds only"].exists, "a blank artist is removed")

        app.buttons["more-sample-riff"].tap()
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        let confirm = app.buttons.matching(identifier: "confirm-delete-song").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "A song is not deleted without asking")
        XCTAssertTrue(card.exists)
        LibraryShots.take("delete-song-after")
        // Saved as more-menu-after.png in docs/screenshots/library/, edit-details-after.png in
        // docs/screenshots/edit-details/ and delete-song-after.png in docs/screenshots/delete-song-dialog/.
        confirm.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: card)
        wait(for: [gone], timeout: 5)
        XCTAssertTrue(app.otherElements["empty-library"].waitForExistence(timeout: 5))
    }
}

/// P7-03 (US-16): folder chips with counts, and making, renaming and deleting a folder and moving a song, with the
/// stand-in cloud. That folders last after a relaunch is checked against the emulators (`LibraryEmulatorUITests`).
@MainActor
final class LibraryFolderUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testAFolderIsMadeASongMovesInAndDeletingTheFolderKeepsTheSong() {
        let app = XCUIApplication.signedIn()
        app.launchArguments += ["-appearance", "light"]
        app.launch()
        let card = app.buttons["song-sample-riff"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["folder-all"].label, "All Songs, 1 song")

        // Make a folder: it is chosen at once, and empty.
        app.buttons["new-folder"].tap()
        let name = app.textFields["folder-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        LibraryShots.take("new-folder-after")
        name.tap()
        name.typeText("Worship Set")
        app.buttons["folder-name-save"].tap()
        let folder = app.buttons["folder-Worship Set"]
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        XCTAssertEqual(folder.label, "Worship Set, 0 songs")
        XCTAssertTrue(app.descendants(matching: .any)["empty-folder"].waitForExistence(timeout: 5))
        XCTAssertFalse(card.exists)

        // Move the song in from its More menu.
        app.buttons["folder-all"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        app.buttons["more-sample-riff"].tap()
        let move = app.buttons["Move to Folder"]
        XCTAssertTrue(move.waitForExistence(timeout: 5))
        move.tap()
        let choice = app.buttons["Worship Set"]
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        XCTAssertEqual(folder.label, "Worship Set, 1 song")
        XCTAssertEqual(app.buttons["folder-all"].label, "All Songs, 1 song", "All Songs still counts every song")
        XCTAssertEqual(card.staticTexts["song-folder"].label, "Folder: Worship Set")
        folder.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["folder-heading"].exists)
        LibraryShots.take("folders-after")

        // Rename it.
        app.buttons["folder-more"].tap()
        app.buttons["Rename folder"].tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 14) + "Sunday Set")
        app.buttons["folder-name-save"].tap()
        let renamed = app.buttons["folder-Sunday Set"]
        XCTAssertTrue(renamed.waitForExistence(timeout: 5))
        XCTAssertEqual(renamed.label, "Sunday Set, 1 song")

        // Delete it, after asking: the song goes back to All Songs.
        app.buttons["folder-more"].tap()
        app.buttons["Delete folder"].tap()
        let confirm = app.buttons.matching(identifier: "confirm-delete-folder").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "A folder is not deleted without asking")
        LibraryShots.take("delete-folder-after")
        confirm.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: renamed)
        wait(for: [gone], timeout: 5)
        XCTAssertTrue(card.waitForExistence(timeout: 5), "deleting a folder never deletes its songs")
        XCTAssertEqual(app.buttons["folder-all"].label, "All Songs, 1 song")
        XCTAssertFalse(card.staticTexts["song-folder"].exists)
        // Saved as new-folder-after.png in docs/screenshots/folder-name/, folders-after.png in
        // docs/screenshots/library/ and delete-folder-after.png in docs/screenshots/delete-folder-dialog/.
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
