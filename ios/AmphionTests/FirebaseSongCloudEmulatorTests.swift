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

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<150 where !condition() {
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

    /// Waits up to 10 s for a document to be gone from the server.
    static func waitUntilGone(_ path: String) async throws {
        for _ in 0..<50 {
            if try await firestoreFields(path) == nil { return }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTFail("\(path) is still on the server")
    }

    private static func firestoreURL(_ path: String, query: String = "") -> URL {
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
