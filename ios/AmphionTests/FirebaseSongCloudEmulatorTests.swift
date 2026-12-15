import CryptoKit
import FirebaseStorage
import XCTest

@testable import Amphion

/// Submitting a song against the Auth, Firestore and Storage emulators, with the real security rules (P3-05).
/// Start them from `firebase/` with `npx firebase emulators:start --only auth,firestore,storage --project demo-amphion`
/// (needs Java). Without them these tests skip, unless `AMPHION_REQUIRE_AUTH_EMULATOR` is set, as CI does.
@MainActor
final class FirebaseSongCloudEmulatorTests: XCTestCase {
    private var scratch: URL!
    private var auth: FirebaseAuthBackend!
    private var cloud: FirebaseSongCloud!

    override func setUp() async throws {
        for port in [FirebaseSetup.emulatorPort, FirebaseSetup.firestorePort, FirebaseSetup.storagePort] {
            try await Emulator.requireRunning(port: port)
        }
        try XCTSkipUnless(FirebaseSetup.usesEmulator, "This build uses the real project, not the emulators.")
        scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        auth = FirebaseAuthBackend(auth: FirebaseSetup.configure())
        cloud = FirebaseSongCloud(firestore: FirebaseSetup.firestore(), storage: FirebaseSetup.storage())
    }

    override func tearDown() async throws {
        try? auth?.signOut()
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
    }

    private func storedDraft() async throws -> SongDraft {
        let file = scratch.appending(path: "take.wav")
        try TestAudio.writeWAV(to: file, seconds: 2, rate: 8_000)
        let store = LocalAudioStore(directory: scratch.appending(path: "store"))
        let audio = try await store.store(fileAt: file, songID: UUID().uuidString)
        return try XCTUnwrap(SongDraft(audio: audio, name: "Sunday riff", artist: " ", folderID: nil))
    }

    func testASubmittedSongIsProcessingAndItsUploadIsTheExactFile() async throws {
        let owner = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123").id
        let draft = try await storedDraft()
        var seen: [Song] = []
        let watch = cloud.watchSongs(owner: owner) { seen = $0 }
        defer { watch.stop() }

        cloud.createSong(draft, owner: owner)
        // Shown at once, before the server has answered.
        try await waitUntil { seen.first?.id == draft.audio.songID }
        XCTAssertEqual(seen.first?.status, .processing)
        XCTAssertEqual(seen.first?.title, "Sunday riff")

        var fractions: [Double] = []
        try await cloud.upload(draft.audio, owner: owner) { fractions.append($0) }
        XCTAssertEqual(fractions.last ?? 0, 1, accuracy: 0.001)

        // The record the rules accepted, as the server holds it.
        let record = try await Emulator.firestoreDocument("users/\(owner)/songs/\(draft.audio.songID)")
        XCTAssertEqual(record["status"]?["stringValue"] as? String, "processing")
        XCTAssertEqual(record["audioSha256"]?["stringValue"] as? String, draft.audio.sha256)
        XCTAssertEqual(record["title"]?["stringValue"] as? String, "Sunday riff")
        XCTAssertNotNil(record["artist"]?["nullValue"], "a blank artist is stored as none")
        XCTAssertNotNil(record["createdAt"]?["timestampValue"])

        // The stored object is byte for byte the local file.
        let object = try await Emulator.storageObject("uploads/\(owner)/\(draft.audio.songID)")
        let hash = SHA256.hash(data: object).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(hash, draft.audio.sha256)
    }

    func testAnUploadForSomeoneElseIsRefused() async throws {
        _ = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123")
        let draft = try await storedDraft()

        do {
            try await cloud.upload(draft.audio, owner: "someone-else") { _ in }
            XCTFail("The rules let a user upload into another user's folder")
        } catch {
            XCTAssertEqual(error, .other)
        }
    }

    /// With no server to reach, as when the network is off, the upload stops and reports it instead of hanging.
    func testAnUploadThatCanNotReachTheServerStopsWithOffline() async throws {
        let owner = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123").id
        let draft = try await storedDraft()
        let unreachable = Storage.storage(url: "gs://unreachable-bucket")
        unreachable.useEmulator(withHost: FirebaseSetup.emulatorHost, port: 9)
        unreachable.maxUploadRetryTime = 2
        let offline = FirebaseSongCloud(firestore: FirebaseSetup.firestore(), storage: unreachable)

        let started = Date()
        do {
            try await offline.upload(draft.audio, owner: owner) { _ in }
            XCTFail("An upload with no server finished")
        } catch {
            XCTAssertEqual(error, .offline)
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 30)
    }

    /// P4-04: the rules let the owner set a Failed song back to Processing, and the call returns only once the server has
    /// it. A Ready song can't be sent back. Deleting removes the record.
    func testRetryAndDeleteOfAFailedSong() async throws {
        let owner = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123").id
        let draft = try await storedDraft()
        let path = "users/\(owner)/songs/\(draft.audio.songID)"
        cloud.createSong(draft, owner: owner)
        _ = try await Emulator.firestoreDocument(path)

        try await Emulator.setStatus("failed", of: path)
        try await cloud.retryProcessing(songID: draft.audio.songID, owner: owner)
        let retried = try await Emulator.firestoreDocument(path)
        XCTAssertEqual(retried["status"]?["stringValue"] as? String, "processing")

        try await Emulator.setStatus("ready", of: path)
        do {
            try await cloud.retryProcessing(songID: draft.audio.songID, owner: owner)
            XCTFail("The rules let a Ready song go back to Processing")
        } catch {
            XCTAssertEqual(error, .other)
        }

        cloud.deleteSong(songID: draft.audio.songID, owner: owner)
        try await Emulator.waitUntilGone(path)
    }

    /// P7-02 (US-03): the rules take a new name and artist from the owner, and deleting a song also deletes its artwork
    /// and an upload left in Storage (RC-17).
    func testARenameReachesTheServerAndDeleteRemovesTheArtworkAndUpload() async throws {
        let owner = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123").id
        let draft = try await storedDraft()
        let songID = draft.audio.songID
        let path = "users/\(owner)/songs/\(songID)"
        cloud.createSong(draft, owner: owner)
        _ = try await Emulator.firestoreDocument(path)

        let details = try XCTUnwrap(SongDetailsEdit(title: "Sunday riff (live)", artist: "Ana"))
        cloud.updateDetails(details, songID: songID, owner: owner)
        var record = try await Emulator.firestoreDocument(path)
        for _ in 0..<50 where record["title"]?["stringValue"] as? String != details.title {
            try await Task.sleep(for: .milliseconds(200))
            record = try await Emulator.firestoreDocument(path)
        }
        XCTAssertEqual(record["title"]?["stringValue"] as? String, "Sunday riff (live)")
        XCTAssertEqual(record["artist"]?["stringValue"] as? String, "Ana")

        try await cloud.upload(draft.audio, owner: owner) { _ in }
        let artwork = FirebaseSetup.storage().reference(withPath: "artwork/\(owner)/\(songID)")
        let metadata = StorageMetadata()
        metadata.contentType = "image/png"
        let artworkError: Error? = await withCheckedContinuation { continuation in
            artwork.putData(Data([0x89, 0x50, 0x4E, 0x47]), metadata: metadata) { _, error in
                continuation.resume(returning: error)
            }
        }
        XCTAssertNil(artworkError)
        let artworkStored = try await Emulator.storageObjectExists("artwork/\(owner)/\(songID)")
        XCTAssertTrue(artworkStored)

        cloud.deleteSong(songID: songID, owner: owner)
        try await Emulator.waitUntilGone(path)
        try await Emulator.waitUntilStorageGone("artwork/\(owner)/\(songID)")
        try await Emulator.waitUntilStorageGone("uploads/\(owner)/\(songID)")
    }

    /// P7-03 (US-16, DD-11): folders against the real rules. A folder is made and renamed, a song moves in, and deleting
    /// the folder moves the song back to All Songs in the same write, without deleting it.
    func testFoldersReachTheServerAndDeletingOneKeepsItsSongs() async throws {
        let owner = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123").id
        var folders: [SongFolder] = []
        let watch = cloud.watchFolders(owner: owner) { folders = $0 }
        defer { watch.stop() }

        let folderID = cloud.createFolder(named: "Worship Set", owner: owner)
        try await waitUntil { folders == [SongFolder(id: folderID, name: "Worship Set")] }
        let folderPath = "users/\(owner)/folders/\(folderID)"
        let made = try await Emulator.firestoreDocument(folderPath)
        XCTAssertEqual(made["name"]?["stringValue"] as? String, "Worship Set")
        XCTAssertNotNil(made["createdAt"]?["timestampValue"])
        cloud.renameFolder(folderID, to: "Sunday", owner: owner)
        try await Emulator.waitUntil(folderPath, field: "name", is: ["stringValue": "Sunday"])

        let draft = try await storedDraft()
        let songPath = "users/\(owner)/songs/\(draft.audio.songID)"
        cloud.createSong(draft, owner: owner)
        _ = try await Emulator.firestoreDocument(songPath)
        cloud.moveSong(draft.audio.songID, to: folderID, owner: owner)
        try await Emulator.waitUntil(songPath, field: "folderId", is: ["stringValue": folderID])

        cloud.deleteFolder(folderID, movingOut: [draft.audio.songID], owner: owner)
        try await Emulator.waitUntilGone(folderPath)
        try await Emulator.waitUntil(songPath, field: "folderId", is: ["nullValue": NSNull()])
        let song = try await Emulator.firestoreDocument(songPath)
        XCTAssertEqual(song["title"]?["stringValue"] as? String, "Sunday riff", "the song is kept")
        try await waitUntil { folders.isEmpty }
    }

    /// P4-03: a Ready song's tab, stored exactly as the processing function stores it (the fixture), is read by its owner
    /// through the real security rules and joins back into the tab the analysis wrote.
    func testAReadySongsTabLoadsFromItsChunks() async throws {
        let owner = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123").id
        let songID = UUID().uuidString
        let stored = try TabChunkTests.stored()
        var record = stored.song
        record["createdAt"] = Date()
        try await Emulator.putDocument("users/\(owner)/songs/\(songID)", fields: record)
        for (id, chunk) in stored.tabs {
            try await Emulator.putDocument("users/\(owner)/songs/\(songID)/tabs/\(id)", fields: chunk)
        }

        let tab = try await cloud.tab(songID: songID, owner: owner)

        XCTAssertEqual(tab.data, try TabChunkTests.sample())
        XCTAssertEqual(tab.chunking.starts, [0])

        // Deleting the song deletes its chunks too: Firestore would otherwise keep them.
        cloud.deleteSong(songID: songID, owner: owner)
        try await Emulator.waitUntilGone("users/\(owner)/songs/\(songID)")
        for id in stored.tabs.keys {
            try await Emulator.waitUntilGone("users/\(owner)/songs/\(songID)/tabs/\(id)")
        }
    }

    /// P6-05: an edit is written through the real rules to the one chunk it is in, and the other chunks are not
    /// touched. Read again from the server, as when the song is reopened after a relaunch, the tab has the edit. Undo
    /// writes the chunk back.
    func testAnEditIsSavedToItsChunkOnlyAndUndoWritesItBack() async throws {
        let owner = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123").id
        let songID = UUID().uuidString
        let sample = try TabChunkTests.sample()
        let middle = sample.downbeats[sample.downbeats.count / 2]
        let stored = TabChunkingTests.stored(sample, starts: [0, middle])
        let path = "users/\(owner)/songs/\(songID)"
        var record = stored.song
        record["createdAt"] = Date()
        try await Emulator.putDocument(path, fields: record)
        for (id, chunk) in stored.tabs {
            try await Emulator.putDocument("\(path)/tabs/\(id)", fields: chunk)
        }
        let tab = try await cloud.tab(songID: songID, owner: owner)
        XCTAssertEqual(tab.data, sample)
        XCTAssertEqual(tab.chunking.starts, [0, middle])

        var times: [String: String] = [:]
        for id in stored.tabs.keys { times[id] = try await Emulator.updateTime("\(path)/tabs/\(id)") }
        let songCloud = try XCTUnwrap(cloud)
        let editor = TabEditor(tab) {
            songCloud.saveTab($0, flaggedCount: $1, songID: songID, owner: owner)
        }
        let note = try XCTUnwrap(sample.guitar?.notes.last)
        XCTAssertGreaterThanOrEqual(note.startTime, middle, "the note is in the second chunk")
        let fret = try XCTUnwrap(note.fret)
        var edited = sample
        NoteEdits(instrument: .guitar).setFret(fret == 0 ? 1 : fret - 1, of: note.id, in: &edited)

        editor.change(to: edited)

        let changed = try await Emulator.waitForChange("\(path)/tabs/guitar_1", since: times["guitar_1"])
        for id in stored.tabs.keys where id != "guitar_1" {
            let time = try await Emulator.updateTime("\(path)/tabs/\(id)")
            XCTAssertEqual(time, times[id], "\(id) was rewritten")
        }
        let saved = try await cloud.tab(songID: songID, owner: owner)
        XCTAssertEqual(saved.data, edited)

        editor.undo()

        _ = try await Emulator.waitForChange("\(path)/tabs/guitar_1", since: changed)
        let undone = try await cloud.tab(songID: songID, owner: owner)
        XCTAssertEqual(undone.data, sample)
    }

    /// P6-02: confirming an unsure note writes the song's new `flaggedCount` through the real rules, in the same batch as
    /// its chunk, and the live Library list shows it. Undo writes the old count back.
    func testConfirmingAnUnsureNoteLowersTheSongsCountToCheck() async throws {
        let owner = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123").id
        let songID = UUID().uuidString
        let sample = try TabChunkTests.sample()
        XCTAssertGreaterThan(sample.flaggedCount, 0, "the fixture has notes to check")
        let stored = TabChunkingTests.stored(sample, starts: [0])
        let path = "users/\(owner)/songs/\(songID)"
        var record = stored.song
        record["createdAt"] = Date()
        record["flaggedCount"] = sample.flaggedCount
        try await Emulator.putDocument(path, fields: record)
        for (id, chunk) in stored.tabs {
            try await Emulator.putDocument("\(path)/tabs/\(id)", fields: chunk)
        }
        var seen: [Song] = []
        let watch = cloud.watchSongs(owner: owner) { seen = $0 }
        defer { watch.stop() }
        try await waitUntil { seen.first?.flaggedCount == sample.flaggedCount }

        let tab = try await cloud.tab(songID: songID, owner: owner)
        let songCloud = try XCTUnwrap(cloud)
        let editor = TabEditor(tab) { songCloud.saveTab($0, flaggedCount: $1, songID: songID, owner: owner) }
        let unsure = try XCTUnwrap(sample.guitar?.notes.first(where: \.isUnsure))
        var confirmed = sample
        NoteEdits(instrument: .guitar).confirm(unsure.id, in: &confirmed)
        let songTime = try await Emulator.updateTime(path)

        editor.change(to: confirmed)

        try await waitUntil { seen.first?.flaggedCount == sample.flaggedCount - 1 }
        let changed = try await Emulator.waitForChange(path, since: songTime)
        let fields = try await Emulator.firestoreDocument(path)
        XCTAssertEqual(fields["flaggedCount"]?["integerValue"] as? String, "\(sample.flaggedCount - 1)")

        editor.undo()

        _ = try await Emulator.waitForChange(path, since: changed)
        let undone = try await Emulator.firestoreDocument(path)
        XCTAssertEqual(undone["flaggedCount"]?["integerValue"] as? String, "\(sample.flaggedCount)")
        try await waitUntil { seen.first?.flaggedCount == sample.flaggedCount }
    }

    func testAChunkMissingOnTheServerGivesNoTab() async throws {
        let owner = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123").id
        let songID = UUID().uuidString
        let stored = try TabChunkTests.stored()
        try await Emulator.putDocument("users/\(owner)/songs/\(songID)", fields: stored.song)
        for (id, chunk) in stored.tabs where id != "bass_0" {
            try await Emulator.putDocument("users/\(owner)/songs/\(songID)/tabs/\(id)", fields: chunk)
        }

        do {
            _ = try await cloud.tab(songID: songID, owner: owner)
            XCTFail("A tab with a missing chunk was returned")
        } catch {
            XCTAssertEqual(error as? TabChunkError, .missingChunk("bass_0"))
        }
    }

    /// P7-01: the live list shows the service's change to Ready, with key and tempo, without asking again.
    func testTheLiveListShowsReadyWithKeyAndTempoAsSoonAsTheServiceSetsIt() async throws {
        let owner = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123").id
        let draft = try await storedDraft()
        var seen: [Song] = []
        let watch = cloud.watchSongs(owner: owner) { seen = $0 }
        defer { watch.stop() }
        cloud.createSong(draft, owner: owner)
        try await waitUntil { seen.first?.status == .processing }
        XCTAssertNil(seen.first?.key)

        let path = "users/\(owner)/songs/\(draft.audio.songID)"
        // The listener shows the phone's own copy at once. Wait for the record to reach the server, or the service's
        // update can land first and the app's queued create then overwrites it.
        _ = try await Emulator.firestoreDocument(path)
        var request = URLRequest(
            url: Emulator.firestoreURL(
                path, query: "?updateMask.fieldPaths=status&updateMask.fieldPaths=key&updateMask.fieldPaths=bpm"))
        request.httpMethod = "PATCH"
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "fields": ["status": ["stringValue": "ready"], "key": ["stringValue": "G major"], "bpm": ["doubleValue": 96]]
        ])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)

        try await waitUntil { seen.first?.status == .ready }
        XCTAssertEqual(seen.first?.key, "G major")
        XCTAssertEqual(seen.first?.bpm, 96)
    }

    /// Waits up to 10 s: a loaded CI runner's emulator took more than 3 s to deliver a change to the listener.
    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(condition())
    }
}

extension Emulator {
    /// A Firestore document's fields, read past the security rules as the emulator's admin. The app queues its writes,
    /// so this waits up to 10 s for the document to reach the server.
    static func firestoreDocument(_ path: String) async throws -> [String: [String: Any]] {
        for _ in 0..<50 {
            if let fields = try await firestoreFields(path) { return fields }
            try await Task.sleep(for: .milliseconds(200))
        }
        let last = try await firestoreFields(path)
        return try XCTUnwrap(last, "\(path) never reached the server")
    }

    /// Sets a song's status as the processing service would, past the security rules.
    static func setStatus(_ status: String, of path: String) async throws {
        var request = URLRequest(url: firestoreURL(path, query: "?updateMask.fieldPaths=status"))
        request.httpMethod = "PATCH"
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["fields": ["status": ["stringValue": status]]])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    }

    /// Writes a whole document as the processing service would, past the security rules.
    static func putDocument(_ path: String, fields: [String: Any]) async throws {
        var request = URLRequest(url: firestoreURL(path))
        request.httpMethod = "PATCH"
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["fields": fields.mapValues(restValue)])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200, path)
    }

    /// A value in the Firestore REST API's typed form.
    private static func restValue(_ value: Any) -> [String: Any] {
        switch value {
        case is NSNull: return ["nullValue": NSNull()]
        case let date as Date: return ["timestampValue": ISO8601DateFormatter().string(from: date)]
        case let string as String: return ["stringValue": string]
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return ["booleanValue": number.boolValue] }
            if CFNumberIsFloatType(number) { return ["doubleValue": number.doubleValue] }
            return ["integerValue": number.stringValue]
        case let list as [Any]: return ["arrayValue": ["values": list.map(restValue)]]
        case let map as [String: Any]: return ["mapValue": ["fields": map.mapValues(restValue)]]
        default: return ["stringValue": "\(value)"]
        }
    }

    /// Waits up to 10 s for a field to hold a value on the server, in the REST API's typed form such as
    /// `["stringValue": "x"]` or `["nullValue": NSNull()]`.
    static func waitUntil(_ path: String, field: String, is value: [String: Any]) async throws {
        let expected = value as NSDictionary
        for _ in 0..<50 {
            if let fields = try await firestoreFields(path), let found = fields[field], expected.isEqual(to: found) {
                return
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTFail("\(path) never had \(field) = \(value)")
    }

    /// Waits up to 10 s for a document to be gone from the server.
    static func waitUntilGone(_ path: String) async throws {
        for _ in 0..<50 {
            if try await firestoreFields(path) == nil { return }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTFail("\(path) is still on the server")
    }

    /// When the server last wrote a document, read past the security rules.
    static func updateTime(_ path: String) async throws -> String? {
        var request = URLRequest(url: firestoreURL(path))
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        let (data, _) = try await URLSession.shared.data(for: request)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["updateTime"] as? String
    }

    /// Waits up to 10 s for the server to write a document again, and returns the new time.
    static func waitForChange(_ path: String, since time: String?) async throws -> String? {
        for _ in 0..<50 {
            let now = try await updateTime(path)
            if now != time { return now }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTFail("\(path) was never written")
        return time
    }

    static func firestoreURL(_ path: String, query: String = "") -> URL {
        URL(
            string: "http://\(FirebaseSetup.emulatorHost):\(FirebaseSetup.firestorePort)/v1/projects/"
                + "\(FirebaseSetup.emulatorProjectID)/databases/(default)/documents/\(path)\(query)")!
    }

    private static func firestoreFields(_ path: String) async throws -> [String: [String: Any]]? {
        var request = URLRequest(url: firestoreURL(path))
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        let (data, _) = try await URLSession.shared.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return json?["fields"] as? [String: [String: Any]]
    }

    /// Whether a Storage object is there, asked past the security rules as the emulator's admin.
    static func storageObjectExists(_ path: String) async throws -> Bool {
        let encoded = try XCTUnwrap(path.addingPercentEncoding(withAllowedCharacters: .alphanumerics))
        let url = URL(
            string: "http://\(FirebaseSetup.emulatorHost):\(FirebaseSetup.storagePort)/v0/b/"
                + "\(FirebaseSetup.emulatorBucket)/o/\(encoded)")!
        var request = URLRequest(url: url)
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: request)
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    /// Waits up to 10 s for a Storage object to be gone.
    static func waitUntilStorageGone(_ path: String) async throws {
        for _ in 0..<50 {
            if try await !storageObjectExists(path) { return }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTFail("\(path) is still in Storage")
    }

    /// A Storage object's bytes, read past the security rules as the emulator's admin.
    static func storageObject(_ path: String) async throws -> Data {
        let encoded = try XCTUnwrap(path.addingPercentEncoding(withAllowedCharacters: .alphanumerics))
        let url = URL(
            string: "http://\(FirebaseSetup.emulatorHost):\(FirebaseSetup.storagePort)/v0/b/"
                + "\(FirebaseSetup.emulatorBucket)/o/\(encoded)?alt=media")!
        var request = URLRequest(url: url)
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        return data
    }
}
