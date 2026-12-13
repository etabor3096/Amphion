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
        let editor = TabEditor(StoredTab(data: data, chunking: TabChunking(starts: [0]))) { _, _ in }
        return SongPlayer(song: song, editor: editor, instrument: .guitar, makeStore: { store })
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

    /// #184: a tap to jump while playing counts as a leap, so the tab scrolls there at once; playing on does not.
    func testAJumpWhilePlayingIsALeapAndPlayingOnIsNot() async throws {
        let player = player(for: sample.song, sample.data)
        await player.load()
        defer { player.close() }
        player.togglePlayback()
        try XCTSkipUnless(player.isPlaying, "This machine has no audio output")
        let before = player.leaps
        for _ in 0..<5 {
            try await Task.sleep(for: .milliseconds(16))
            player.tick()
        }
        XCTAssertEqual(player.leaps, before, "Playing on is followed smoothly")

        player.jump(to: 12)
        XCTAssertEqual(player.leaps, before + 1)
        player.jump(to: 2)
        XCTAssertEqual(player.leaps, before + 2, "Back, as when a loop starts over")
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

    /// US-11: Undo takes edits back newest first, across the notes and the chords, and is off when there is none.
    func testUndoTakesEditsBackInOrder() throws {
        let player = player(for: sample.song, sample.data)
        let note = try XCTUnwrap(player.notes.first)
        let chord = try XCTUnwrap(player.data.chords.first)
        let fret = try XCTUnwrap(note.fret)
        XCTAssertFalse(player.canUndo)

        player.edit { edits, data in edits.setFret(fret + 1, of: note.id, in: &data) }
        let afterFret = player.data
        player.renameChord(chord.id, to: chord.name == "C" ? "D" : "C")
        player.edit { edits, data in edits.delete(note.id, in: &data) }
        XCTAssertFalse(player.notes.contains { $0.id == note.id })

        player.undo()
        XCTAssertEqual(player.notes.first { $0.id == note.id }?.fret, fret + 1, "the delete is undone first")
        player.undo()
        XCTAssertEqual(player.data, afterFret, "then the chord")
        XCTAssertEqual(player.layout, TabLayout(data: afterFret, instrument: .guitar), "and the tab redraws")
        player.undo()
        XCTAssertEqual(player.data, sample.data, "then the fret")
        XCTAssertFalse(player.canUndo)
        player.undo()
        XCTAssertEqual(player.data, sample.data)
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
