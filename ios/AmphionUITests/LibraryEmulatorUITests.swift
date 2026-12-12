import XCTest

/// The Library against the Auth and Firestore emulators (P7-01): a song the service sets Ready changes on its card with
/// no refresh, opens its tab from the cloud, and the list is the same after a relaunch. The test stands in for the
/// processing service by writing the record and chunks it would write (`AmphionTests/Fixtures/sample-song-firestore.json`).
/// Without the emulators this skips, unless `AMPHION_REQUIRE_AUTH_EMULATOR` is set, as CI does.
@MainActor
final class LibraryEmulatorUITests: XCTestCase {
    private let app = XCUIApplication()
    private let password = "guitar123"
    /// The sample's ID, so Debug builds put its audio on the phone and the tab can play.
    private let songID = "sample-riff"

    override func setUp() async throws {
        continueAfterFailure = false
        for port in [9099, 8080] {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)")!)
            request.timeoutInterval = 15
            // Asked up to three times: on a busy CI runner one probe has timed out while the emulator was running.
            var running = false
            for attempt in 0..<3 where !running {
                if attempt > 0 { try await Task.sleep(for: .seconds(2)) }
                running = (try? await URLSession.shared.data(for: request)) != nil
            }
            if !running {
                if ProcessInfo.processInfo.environment["AMPHION_REQUIRE_AUTH_EMULATOR"] != nil {
                    XCTFail("No emulator is running on port \(port).")
                }
                throw XCTSkip("No emulator is running on port \(port).")
            }
        }
        app.launchArguments += ["-use-auth-emulator", "-appearance", "light"]
    }

    func testAProcessingSongTurnsReadyLiveOpensAndIsStillThereAfterARelaunch() async throws {
        let email = "player-\(UUID().uuidString.prefix(8).lowercased())@example.com"
        let owner = try await EmulatorREST.signUp(email: email, password: password)
        let fixture = try EmulatorREST.fixture()
        let path = "users/\(owner)/songs/\(songID)"
        var record = fixture.song.filter { ["title", "duration", "audioSha256"].contains($0.key) }
        record["status"] = "processing"
        record["artist"] = NSNull()
        record["folderId"] = NSNull()
        record["createdAt"] = Date()
        try await EmulatorREST.put(path, fields: record)

        app.launch()
        signIn(email: email)
        let card = app.descendants(matching: .any)["song-\(songID)"]
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        let status = card.staticTexts["song-status"]
        XCTAssertTrue(status.label.hasPrefix("Processing · Today · "), status.label)
        LibraryShots.take("library-live-processing-after")

        // The service's work: every chunk, then Ready with the results.
        for (id, chunk) in fixture.tabs {
            try await EmulatorREST.put("\(path)/tabs/\(id)", fields: chunk)
        }
        var ready = fixture.song
        ready["createdAt"] = record["createdAt"]
        ready["artist"] = NSNull()
        ready["folderId"] = NSNull()
        try await EmulatorREST.put(path, fields: ready)

        let readyCard = app.buttons["song-\(songID)"]
        XCTAssertTrue(readyCard.waitForExistence(timeout: 15), "Ready shows without a refresh")
        XCTAssertTrue(readyCard.staticTexts["song-status"].label.hasPrefix("Ready · Today · "))
        XCTAssertEqual(readyCard.staticTexts["song-details"].label, "Key G major, Tempo 96 BPM")
        LibraryShots.take("library-live-ready-after")

        readyCard.tap()
        XCTAssertTrue(app.staticTexts["song-title"].waitForExistence(timeout: 15), "the tab opens from the cloud")
        XCTAssertEqual(app.staticTexts["tab-heading"].label, "Guitar tab")

        app.terminate()
        app.launch()
        let again = app.buttons["song-\(songID)"]
        XCTAssertTrue(again.waitForExistence(timeout: 15), "the list is the same after a relaunch")
        XCTAssertEqual(again.staticTexts["song-details"].label, "Key G major, Tempo 96 BPM")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'song-'")).count, 1)
    }

    /// P7-02 (US-03): a rename is on the server and on the card after a relaunch; a deleted song, with its tab, is gone
    /// from the server and from the Library after a relaunch.
    func testARenameLastsAfterARelaunchAndADeletedSongIsGoneFromTheCloud() async throws {
        let email = "player-\(UUID().uuidString.prefix(8).lowercased())@example.com"
        let owner = try await EmulatorREST.signUp(email: email, password: password)
        let fixture = try EmulatorREST.fixture()
        let id = "rename-\(UUID().uuidString.prefix(8).lowercased())"
        let path = "users/\(owner)/songs/\(id)"
        for (chunk, fields) in fixture.tabs {
            try await EmulatorREST.put("\(path)/tabs/\(chunk)", fields: fields)
        }
        var record = fixture.song
        record["title"] = "Old name"
        record["artist"] = NSNull()
        record["folderId"] = NSNull()
        record["createdAt"] = Date()
        try await EmulatorREST.put(path, fields: record)

        app.launch()
        signIn(email: email)
        let card = app.buttons["song-\(id)"]
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        app.buttons["more-\(id)"].tap()
        app.buttons["Edit details"].tap()
        let name = app.textFields["edit-song-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "New name")
        app.buttons["edit-details-save"].tap()
        XCTAssertTrue(card.staticTexts["New name"].waitForExistence(timeout: 5))
        try await EmulatorREST.waitUntil(path, title: "New name")

        app.terminate()
        app.launch()
        let renamed = app.buttons["song-\(id)"]
        XCTAssertTrue(renamed.waitForExistence(timeout: 15))
        XCTAssertTrue(renamed.staticTexts["New name"].exists, "the rename is kept after a relaunch")

        app.buttons["more-\(id)"].tap()
        app.buttons["Delete"].tap()
        let confirm = app.buttons.matching(identifier: "confirm-delete-song").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.otherElements["empty-library"].waitForExistence(timeout: 10))
        try await EmulatorREST.waitUntilGone(path)
        for chunk in fixture.tabs.keys {
            try await EmulatorREST.waitUntilGone("\(path)/tabs/\(chunk)")
        }

        app.terminate()
        app.launch()
        XCTAssertTrue(app.otherElements["empty-library"].waitForExistence(timeout: 15), "still gone after a relaunch")
        XCTAssertFalse(app.buttons["song-\(id)"].exists)
    }

    /// P7-03 (US-16): a new folder and a song moved into it are there after a relaunch, with the right counts; deleting
    /// the folder keeps the song, also after a relaunch.
    func testFoldersLastAfterARelaunchAndDeletingOneKeepsItsSong() async throws {
        let email = "player-\(UUID().uuidString.prefix(8).lowercased())@example.com"
        let owner = try await EmulatorREST.signUp(email: email, password: password)
        let fixture = try EmulatorREST.fixture()
        let id = "folder-song-\(UUID().uuidString.prefix(8).lowercased())"
        var record = fixture.song
        record["artist"] = NSNull()
        record["folderId"] = NSNull()
        record["createdAt"] = Date()
        try await EmulatorREST.put("users/\(owner)/songs/\(id)", fields: record)

        app.launch()
        signIn(email: email)
        XCTAssertTrue(app.buttons["song-\(id)"].waitForExistence(timeout: 15))
        app.buttons["new-folder"].tap()
        let name = app.textFields["folder-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Gigs")
        app.buttons["folder-name-save"].tap()
        XCTAssertTrue(app.buttons["folder-Gigs"].waitForExistence(timeout: 5))
        app.buttons["folder-all"].tap()
        app.buttons["more-\(id)"].tap()
        app.buttons["Move to Folder"].tap()
        app.buttons["Gigs"].tap()
        XCTAssertTrue(app.buttons["folder-Gigs"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["folder-Gigs"].label, "Gigs, 1 song")
        try await EmulatorREST.waitUntilSongIsInAFolder("users/\(owner)/songs/\(id)")

        app.terminate()
        app.launch()
        let chip = app.buttons["folder-Gigs"]
        XCTAssertTrue(chip.waitForExistence(timeout: 15), "the folder is kept after a relaunch")
        XCTAssertEqual(chip.label, "Gigs, 1 song")
        XCTAssertEqual(app.buttons["folder-all"].label, "All Songs, 1 song")

        chip.tap()
        app.buttons["folder-more"].tap()
        app.buttons["Delete folder"].tap()
        let confirm = app.buttons.matching(identifier: "confirm-delete-folder").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["song-\(id)"].waitForExistence(timeout: 10))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["song-\(id)"].waitForExistence(timeout: 15), "the song is kept after a relaunch")
        XCTAssertFalse(app.buttons["folder-Gigs"].exists)
        XCTAssertEqual(app.buttons["folder-all"].label, "All Songs, 1 song")
        let song = try await EmulatorREST.get("users/\(owner)/songs/\(id)")
        XCTAssertNotNil(song?["folderId"]?["nullValue"], "the song is back in All Songs on the server")
    }

    private func signIn(email: String) {
        if app.tabBars.buttons["Settings"].waitForExistence(timeout: 3) {
            app.tabBars.buttons["Settings"].tap()
            app.buttons["account-card"].tap()
            app.buttons["sign-out"].tap()
        }
        let emailField = app.textFields["email"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 10))
        emailField.tapUntilFocused()
        emailField.typeText(email)
        if app.buttons["Show password"].exists { app.buttons["Show password"].tapClearOfKeyboard(in: app) }
        app.textFields["password"].tapUntilFocused()
        app.textFields["password"].typeText(password)
        app.buttons["sign-in"].tapClearOfKeyboard(in: app)
        XCTAssertTrue(app.tabBars.buttons["Library"].waitForExistence(timeout: 30))
    }
}

/// The emulators' REST endpoints, for what the processing service and a new account would do.
@MainActor
enum EmulatorREST {
    static let project = "demo-amphion"

    /// A new email account; returns its uid.
    static func signUp(email: String, password: String) async throws -> String {
        var request = URLRequest(
            url: URL(string: "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=emulator-only")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "email": email, "password": password, "returnSecureToken": true,
        ])
        let (data, _) = try await URLSession.shared.data(for: request)
        let body = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return try XCTUnwrap(body?["localId"] as? String, String(decoding: data, as: UTF8.self))
    }

    /// Writes a whole document as the emulator's admin, past the security rules, as the service does.
    static func put(_ path: String, fields: [String: Any]) async throws {
        let url = URL(
            string: "http://127.0.0.1:8080/v1/projects/\(project)/databases/(default)/documents/\(path)")!
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["fields": fields.mapValues(value)])
        let (data, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200, String(decoding: data, as: UTF8.self))
    }

    /// A document's fields as the server holds them, read as the emulator's admin; `nil` when it isn't there.
    static func get(_ path: String) async throws -> [String: [String: Any]]? {
        let url = URL(
            string: "http://127.0.0.1:8080/v1/projects/\(project)/databases/(default)/documents/\(path)")!
        var request = URLRequest(url: url)
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        let (data, _) = try await URLSession.shared.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return json?["fields"] as? [String: [String: Any]]
    }

    /// Waits up to 10 s for a song's title to reach the server.
    static func waitUntil(_ path: String, title: String) async throws {
        for _ in 0..<50 {
            if try await get(path)?["title"]?["stringValue"] as? String == title { return }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTFail("\(path) never got the title \(title)")
    }

    /// Waits up to 10 s for a song to have a folder on the server.
    static func waitUntilSongIsInAFolder(_ path: String) async throws {
        for _ in 0..<50 {
            if try await get(path)?["folderId"]?["stringValue"] != nil { return }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTFail("\(path) never got a folder")
    }

    /// Waits up to 10 s for a document to be gone from the server.
    static func waitUntilGone(_ path: String) async throws {
        for _ in 0..<50 {
            if try await get(path) == nil { return }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTFail("\(path) is still on the server")
    }

    /// The record and chunks the processing function writes for the sample song.
    static func fixture() throws -> (song: [String: Any], tabs: [String: [String: Any]]) {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../AmphionTests/Fixtures/sample-song-firestore.json")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let song = try XCTUnwrap(json?["song"] as? [String: Any])
        let tabs = try XCTUnwrap(json?["tabs"] as? [String: [String: Any]])
        return (song, tabs)
    }

    private static func value(_ value: Any) -> [String: Any] {
        switch value {
        case is NSNull: return ["nullValue": NSNull()]
        case let date as Date: return ["timestampValue": ISO8601DateFormatter().string(from: date)]
        case let string as String: return ["stringValue": string]
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return ["booleanValue": number.boolValue] }
            if CFNumberIsFloatType(number) { return ["doubleValue": number.doubleValue] }
            return ["integerValue": number.stringValue]
        case let list as [Any]: return ["arrayValue": ["values": list.map(Self.value)]]
        case let map as [String: Any]: return ["mapValue": ["fields": map.mapValues(Self.value)]]
        default: return ["stringValue": "\(value)"]
        }
    }
}
