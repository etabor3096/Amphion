import XCTest

@testable import Amphion

/// Song artwork against the Auth, Firestore and Storage emulators, with the real security rules (US-18, RC-17, DD-13).
/// Start them as for `FirebaseSongCloudEmulatorTests`; without them these tests skip, unless
/// `AMPHION_REQUIRE_AUTH_EMULATOR` is set, as CI does.
@MainActor
final class FirebaseArtworkEmulatorTests: XCTestCase {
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

    private func newSong(owner: String) async throws -> String {
        let file = scratch.appending(path: "take.wav")
        try TestAudio.writeWAV(to: file, seconds: 1, rate: 8_000)
        let audio = try await LocalAudioStore(directory: scratch.appending(path: "store"))
            .store(fileAt: file, songID: UUID().uuidString)
        let draft = try XCTUnwrap(SongDraft(audio: audio, name: "Porch riff", artist: "", folderID: nil))
        cloud.createSong(draft, owner: owner)
        _ = try await Emulator.firestoreDocument("users/\(owner)/songs/\(audio.songID)")
        return audio.songID
    }

    private func artwork() throws -> Data {
        let image = try ArtworkImage.open(try XCTUnwrap(StandInPhotos.image(width: 1600, height: 1200, type: .png)))
        return try ArtworkImage.artwork(from: image, crop: CGRect(x: 200, y: 0, width: 1200, height: 1200))
    }

    /// The picture is stored as a JPEG under the owner, the record gets its date, another iPhone sees the same version
    /// and fetches the same bytes, and Reset to Default clears both.
    func testArtworkIsStoredSeenElsewhereAndReset() async throws {
        let owner = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123").id
        let songID = try await newSong(owner: owner)
        let path = "users/\(owner)/songs/\(songID)"
        let jpeg = try artwork()
        let date = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 * 1000).rounded() / 1000)

        try await cloud.uploadArtwork(jpeg, songID: songID, owner: owner, updatedAt: date)

        let stored = try await Emulator.storageObject("artwork/\(owner)/\(songID)")
        XCTAssertEqual(stored, jpeg)
        var record = try await Emulator.firestoreDocument(path)
        for _ in 0..<50 where record["artworkUpdatedAt"]?["timestampValue"] == nil {
            try await Task.sleep(for: .milliseconds(200))
            record = try await Emulator.firestoreDocument(path)
        }
        XCTAssertNotNil(record["artworkUpdatedAt"]?["timestampValue"])

        // Another iPhone: a second listener reads the version from the record, and the same picture from Storage.
        var seen: [Song] = []
        let watch = cloud.watchSongs(owner: owner) { seen = $0 }
        defer { watch.stop() }
        try await waitUntil { seen.first?.artworkUpdatedAt != nil }
        var expected = try XCTUnwrap(seen.first)
        expected.artworkUpdatedAt = date
        XCTAssertEqual(seen.first?.artworkVersion, expected.artworkVersion)
        let fetched = try await cloud.artwork(songID: songID, owner: owner)
        XCTAssertEqual(fetched, jpeg)

        cloud.resetArtwork(songID: songID, owner: owner)
        try await Emulator.waitUntil(path, field: "artworkUpdatedAt", is: ["nullValue": NSNull()])
        try await Emulator.waitUntilStorageGone("artwork/\(owner)/\(songID)")
    }

    /// The rules refuse a picture over 1 MB, so the app's own limit can't be skipped (RC-17).
    func testAPictureOver1MBIsRefused() async throws {
        let owner = try await auth.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: "guitar123").id
        let songID = try await newSong(owner: owner)
        do {
            try await cloud.uploadArtwork(
                Data(count: ArtworkImage.maxBytes + 1), songID: songID, owner: owner, updatedAt: Date())
            XCTFail("the rules allow at most 1 MB")
        } catch {
            XCTAssertEqual(error, .other)
        }
        let stored = try await Emulator.storageObjectExists("artwork/\(owner)/\(songID)")
        XCTAssertFalse(stored)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<150 where !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(condition())
    }
}
