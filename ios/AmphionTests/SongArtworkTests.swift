import XCTest

@testable import Amphion

/// US-18 on the stand-in cloud: a new picture shows at once, reaches the cloud, shows on another iPhone and after a
/// relaunch, and can be reset. A failed upload puts the old picture back. The Firebase side is
/// `FirebaseArtworkEmulatorTests`.
@MainActor
final class SongArtworkTests: XCTestCase {
    private var scratch: URL!
    private let songID = SampleSong.songID

    override func setUp() async throws {
        scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: scratch)
    }

    /// One iPhone signed in to the account: its own songs list and its own picture cache.
    private func phone(_ cloud: StandInSongCloud, cache name: String = UUID().uuidString) -> SongsModel {
        let songs = SongsModel(
            owner: "ana", cloud: cloud, defaults: UserDefaults(suiteName: "song-artwork-tests")!,
            artworkCache: ArtworkCache(directory: scratch.appending(path: name)))
        songs.start()
        return songs
    }

    private func photo() throws -> Data {
        let image = try ArtworkImage.open(try XCTUnwrap(StandInPhotos.image(width: 1600, height: 1200, type: .png)))
        return try ArtworkImage.artwork(from: image, crop: CGRect(x: 200, y: 0, width: 1200, height: 1200))
    }

    private func song(in songs: SongsModel) throws -> Song {
        try XCTUnwrap(songs.songs.first { $0.id == songID })
    }

    func testEverySongStartsWithGeneratedArt() throws {
        let songs = phone(StandInSongCloud())
        let song = try song(in: songs)
        XCTAssertNil(song.artworkUpdatedAt)
        XCTAssertNil(songs.picture(for: song))
    }

    func testANewPictureShowsAtOnceThenReachesTheCloud() async throws {
        let cloud = StandInSongCloud()
        let songs = phone(cloud)
        let jpeg = try photo()

        let saving = Task { await songs.setArtwork(jpeg, for: songID) }
        for _ in 0..<100 where !songs.savingArtwork.contains(songID) { await Task.yield() }
        XCTAssertTrue(songs.savingArtwork.contains(songID))
        XCTAssertNotNil(try song(in: songs).artworkUpdatedAt, "shown before the upload finishes")
        XCTAssertNotNil(songs.picture(for: try song(in: songs)))

        let failure = await saving.value
        XCTAssertNil(failure)
        XCTAssertFalse(songs.savingArtwork.contains(songID))
        let stored = try await cloud.artwork(songID: songID, owner: "ana")
        XCTAssertEqual(stored, jpeg)
        XCTAssertNotNil(songs.picture(for: try song(in: songs)))
    }

    func testAnotherIPhoneAndARelaunchShowTheSamePicture() async throws {
        let cloud = StandInSongCloud()
        let first = phone(cloud, cache: "first")
        let failure = await first.setArtwork(try photo(), for: songID)
        XCTAssertNil(failure)
        let version = try song(in: first).artworkVersion

        // Another iPhone: the live list brings the new date, and the picture is fetched from the cloud.
        let second = phone(cloud, cache: "second")
        let seen = try song(in: second)
        XCTAssertEqual(seen.artworkVersion, version)
        XCTAssertNil(second.picture(for: seen))
        await second.loadArtwork(for: seen)
        XCTAssertNotNil(second.picture(for: seen))

        // The first iPhone relaunched, offline: the picture comes from its cache.
        // The stored picture gone, but the record still pointing at it, as when the phone is offline.
        cloud.artworks[songID] = nil
        let relaunched = phone(cloud, cache: "first")
        let again = try song(in: relaunched)
        await relaunched.loadArtwork(for: again)
        XCTAssertNotNil(relaunched.picture(for: again))
    }

    func testResetGoesBackToGeneratedArtEverywhere() async throws {
        let cloud = StandInSongCloud()
        let songs = phone(cloud)
        _ = await songs.setArtwork(try photo(), for: songID)

        songs.resetArtwork(of: songID)

        let song = try song(in: songs)
        XCTAssertNil(song.artworkUpdatedAt)
        XCTAssertNil(songs.picture(for: song))
        let other = phone(cloud)
        XCTAssertNil(try self.song(in: other).artworkUpdatedAt)
        do {
            _ = try await cloud.artwork(songID: songID, owner: "ana")
            XCTFail("the stored picture is deleted")
        } catch {}
    }

    func testAFailedUploadPutsTheOldPictureBack() async throws {
        let cloud = StandInSongCloud()
        let songs = phone(cloud)
        _ = await songs.setArtwork(try photo(), for: songID)
        let before = try song(in: songs).artworkVersion
        try await Task.sleep(for: .milliseconds(5))

        cloud.failNextArtwork = true
        let failure = await songs.setArtwork(try photo(), for: songID)

        XCTAssertEqual(failure, .offline)
        let song = try song(in: songs)
        XCTAssertEqual(song.artworkVersion, before)
        XCTAssertNotNil(songs.picture(for: song), "the old picture shows again")
    }

    func testDeletingASongForgetsItsPicture() async throws {
        let cloud = StandInSongCloud()
        let songs = phone(cloud)
        _ = await songs.setArtwork(try photo(), for: songID)
        await songs.delete(songID)
        XCTAssertNil(songs.pictures[songID])
        do {
            _ = try await cloud.artwork(songID: songID, owner: "ana")
            XCTFail("the stored picture goes with its song")
        } catch {}
    }

    func testTheGeneratedArtIsTheSameForASongOnEveryLaunch() {
        XCTAssertEqual(DefaultArtwork.variant(for: "sample-riff"), DefaultArtwork.variant(for: "sample-riff"))
        let variants = Set((0..<200).map { DefaultArtwork.variant(for: "song-\($0)") })
        XCTAssertEqual(variants, [0, 1, 2, 3], "all four designs are used")
    }

    func testTheVersionSurvivesTheTripThroughTheCloud() {
        var song = Song(id: "a", title: "Riff", artist: nil, status: .ready, duration: 1, audioSha256: "", createdAt: Date())
        song.artworkUpdatedAt = Date(timeIntervalSince1970: 1_765_000_000.123)
        let version = song.artworkVersion
        // Firestore keeps microseconds: the date read back differs by a fraction of one.
        song.artworkUpdatedAt = Date(timeIntervalSince1970: 1_765_000_000.123_000_4)
        XCTAssertEqual(song.artworkVersion, version)
        XCTAssertEqual(version, 1_765_000_000_123)
    }
}
