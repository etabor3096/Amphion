import XCTest

@testable import Amphion

@MainActor
final class SongPlayerTests: XCTestCase {
    private var scratch: URL!
    private var store: LocalAudioStore!
    private var sample: ReadySong!

    override func setUp() async throws {
        scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        store = LocalAudioStore(directory: scratch.appending(path: "store"))
        sample = try XCTUnwrap(SampleSong.load())
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: scratch)
    }

    private func player(for song: Song, _ data: TabData) -> SongPlayer {
        let store = store!
        return SongPlayer(song: song, data: data, instrument: .guitar, makeStore: { store })
    }

    func testTheSamplesAudioOpens() async throws {
        let player = player(for: sample.song, sample.data)
        await player.load()

        XCTAssertEqual(player.audio, .ready)
        XCTAssertEqual(try XCTUnwrap(player.engine).duration, sample.data.duration, accuracy: 0.1)
        player.close()
    }

    /// Rule A4: audio that is not the file the tab was made from is never played.
    func testDraggingToTheEndWhilePlayingStaysAtTheEnd() async throws {
        let sample = try XCTUnwrap(SampleSong.load())
        let player = player(for: sample.song, sample.data)
        await player.load()
        defer { player.close() }
        player.togglePlayback()
        try XCTSkipUnless(player.isPlaying, "This machine has no audio output")

        player.beginScrub()
        player.scrub(to: sample.data.duration)
        player.endScrub()

        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.time, sample.data.duration, accuracy: 0.1)
    }

    func testDifferentAudioIsNotOpened() async throws {
        var song = sample.song
        song = Song(
            id: "other", title: song.title, artist: nil, status: .ready, duration: song.duration,
            audioSha256: song.audioSha256, createdAt: song.createdAt)
        let file = scratch.appending(path: "other.m4a")
        let audio = try XCTUnwrap(Bundle.main.url(forResource: "sample-song", withExtension: "m4a"))
        var bytes = try Data(contentsOf: audio)
        bytes.append(0)
        try bytes.write(to: file)
        try await store.store(fileAt: file, songID: "other")
        let player = player(for: song, sample.data)

        await player.load()

        XCTAssertEqual(player.audio, .unavailable)
        XCTAssertNil(player.engine)
    }

    func testMissingAudioIsUnavailable() async {
        let song = Song(
            id: "missing", title: "", artist: nil, status: .ready, duration: 1,
            audioSha256: sample.data.audioSha256, createdAt: .distantPast)
        let player = player(for: song, sample.data)

        await player.load()

        XCTAssertEqual(player.audio, .unavailable)
    }

    func testTheNotesSoundingAtATime() throws {
        let layout = TabLayout(data: sample.data, instrument: .guitar)
        let first = layout.rows[0].columns[0].notes[0]
        let row = layout.rows[0]

        XCTAssertEqual(
            SongPlayer.sounding(in: row, at: first.startTime + 0.01).map(\.note.id), [first.id])
        XCTAssertFalse(
            SongPlayer.sounding(in: row, at: first.startTime + first.duration + 0.001).map(\.note.id)
                .contains(first.id))
        XCTAssertTrue(SongPlayer.sounding(in: row, at: 0).isEmpty)
    }
}
