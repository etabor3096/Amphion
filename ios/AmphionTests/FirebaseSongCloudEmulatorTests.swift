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

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<150 where !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(condition())
    }
}

extension Emulator {
    static func requireRunning(port: Int) async throws {
        var request = URLRequest(url: URL(string: "http://\(FirebaseSetup.emulatorHost):\(port)")!)
        request.timeoutInterval = 15
        if (try? await URLSession.shared.data(for: request)) != nil { return }
        if ProcessInfo.processInfo.environment["AMPHION_REQUIRE_AUTH_EMULATOR"] != nil {
            XCTFail("No emulator is running on port \(port).")
        }
        throw XCTSkip("No emulator is running on port \(port).")
    }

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

    private static func firestoreFields(_ path: String) async throws -> [String: [String: Any]]? {
        let url = URL(
            string: "http://\(FirebaseSetup.emulatorHost):\(FirebaseSetup.firestorePort)/v1/projects/"
                + "\(FirebaseSetup.emulatorProjectID)/databases/(default)/documents/\(path)")!
        var request = URLRequest(url: url)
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
