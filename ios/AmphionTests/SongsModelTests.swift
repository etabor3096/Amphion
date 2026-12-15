import XCTest

@testable import Amphion

@MainActor
final class SongsModelTests: XCTestCase {
    private var scratch: URL!
    private var store: LocalAudioStore!
    private var defaults: UserDefaults!
    private let suite = "songs-model-tests"

    override func setUp() async throws {
        scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        store = LocalAudioStore(directory: scratch.appending(path: "store"))
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: scratch)
    }

    private func model(_ cloud: FakeCloud) -> SongsModel {
        let store = store!
        return SongsModel(owner: "ana", cloud: cloud, defaults: defaults, makeStore: { store })
    }

    private func draft(_ songID: String = "song-1") async throws -> SongDraft {
        let file = scratch.appending(path: "\(songID).wav")
        try TestAudio.writeWAV(to: file, seconds: 1, rate: 8_000)
        let audio = try await store.store(fileAt: file, songID: songID)
        return try XCTUnwrap(SongDraft(audio: audio, name: "Riff", artist: "", folderID: nil))
    }

    func testSubmitWritesTheRecordBeforeSendingTheAudio() async throws {
        let cloud = FakeCloud()
        let songs = model(cloud)
        let draft = try await draft()

        await songs.submit(draft)

        XCTAssertEqual(cloud.calls, ["create song-1 Riff", "upload song-1"])
        XCTAssertNil(songs.uploads["song-1"])
        XCTAssertTrue(songs.pending.isEmpty)
    }

    func testAFailedUploadKeepsTheSongForRetry() async throws {
        let cloud = FakeCloud()
        cloud.failures = [.offline]
        let songs = model(cloud)

        await songs.submit(try await draft())

        XCTAssertEqual(songs.uploads["song-1"], .failed(.offline))
        XCTAssertEqual(songs.pending, ["song-1"])

        await songs.retry("song-1")

        XCTAssertNil(songs.uploads["song-1"])
        XCTAssertTrue(songs.pending.isEmpty)
        XCTAssertEqual(cloud.calls, ["create song-1 Riff", "upload song-1", "upload song-1"])
        XCTAssertEqual(cloud.uploaded.last?.sha256, LocalAudioStore.fingerprintOrNil(cloud.uploaded.last?.url))
    }

    func testProgressIsShownWhileSending() async throws {
        let cloud = FakeCloud()
        let songs = model(cloud)
        cloud.onProgress = { XCTAssertEqual(songs.uploads["song-1"], .sending(0.5)) }
        await songs.submit(try await draft())
        XCTAssertEqual(cloud.progressChecks, 1)
    }

    func testUnfinishedUploadsAreSentAgainAfterRelaunch() async throws {
        let cloud = FakeCloud()
        cloud.failures = [.other]
        let first = model(cloud)
        await first.submit(try await draft())
        XCTAssertEqual(first.pending, ["song-1"])

        let reopened = model(cloud)
        reopened.start()
        XCTAssertEqual(cloud.calls.filter { $0 == "upload song-1" }.count, 1, "nothing is sent before the list arrives")
        cloud.send([song("song-1", .processing)])
        try await waitUntil { reopened.pending.isEmpty }

        XCTAssertEqual(cloud.calls.filter { $0 == "upload song-1" }.count, 2)
        XCTAssertTrue(cloud.watching)
        reopened.stop()
        XCTAssertFalse(cloud.watching)
    }

    func testRetryWithoutTheLocalCopyGivesUp() async throws {
        let cloud = FakeCloud()
        cloud.failures = [.offline]
        let songs = model(cloud)
        await songs.submit(try await draft())
        try await store.delete(songID: "song-1")

        await songs.retry("song-1")

        XCTAssertNil(songs.uploads["song-1"])
        XCTAssertTrue(songs.pending.isEmpty)
    }

    func testTheLiveListComesFromTheCloud() {
        let cloud = FakeCloud()
        let songs = model(cloud)
        songs.start()
        let song = Song(
            id: "s", title: "Riff", artist: nil, status: .processing, duration: 1, audioSha256: "", createdAt: Date())
        cloud.send([song])
        XCTAssertEqual(songs.songs, [song])
    }

    func testTheLibraryKnowsWhenTheFirstListHasArrived() {
        let cloud = FakeCloud()
        let songs = model(cloud)
        songs.start()
        XCTAssertFalse(songs.hasLoaded, "no empty state before the list arrives")
        cloud.send([])
        XCTAssertTrue(songs.hasLoaded)
        XCTAssertTrue(songs.songs.isEmpty)
    }

    func testOpeningAReadySongReadsItsTabFromTheOwnersCloud() async throws {
        let cloud = FakeCloud()
        let songs = model(cloud)
        let ready = song("song-1", .ready)
        do {
            _ = try await songs.editor(for: ready)
            XCTFail("A song with no tab in the cloud opened")
        } catch {}
        let sample = try XCTUnwrap(SampleSong.load())
        cloud.tabs["song-1"] = StoredTab(data: sample.data, chunking: TabChunking(starts: [0]))
        let editor = try await songs.editor(for: ready)
        XCTAssertEqual(editor.data, sample.data)
        XCTAssertEqual(cloud.calls, ["tab ana song-1", "tab ana song-1"])
    }

    /// P6-05: an edit is saved to the owner's song, only to the chunk it changed. Reopened in the same session, the song
    /// keeps its undo history; if the stored tab changed meanwhile, the history no longer applies and is dropped.
    func testEditsAreSavedAndUndoLastsForTheSession() async throws {
        let cloud = FakeCloud()
        let songs = model(cloud)
        let ready = song("song-1", .ready)
        let sample = try XCTUnwrap(SampleSong.load())
        cloud.tabs["song-1"] = StoredTab(data: sample.data, chunking: TabChunking(starts: [0, 1_000]))
        let editor = try await songs.editor(for: ready)
        let chord = try XCTUnwrap(sample.data.chords.first)

        var renamed = sample.data
        ChordEdits.rename(chord.id, to: chord.name == "C" ? "D" : "C", in: &renamed)
        editor.change(to: renamed)

        XCTAssertEqual(cloud.saved.count, 1)
        XCTAssertEqual(cloud.saved.first?.songID, "song-1")
        XCTAssertEqual(cloud.saved.first?.edits.map(\.documentID), ["chords_0"])
        XCTAssertEqual(cloud.tabs["song-1"]?.data, renamed)

        let reopened = try await songs.editor(for: ready)
        XCTAssertTrue(reopened === editor)
        XCTAssertTrue(reopened.canUndo)

        var elsewhere = renamed
        ChordEdits.rename(chord.id, to: "E", in: &elsewhere)
        cloud.tabs["song-1"]?.data = elsewhere
        let fresh = try await songs.editor(for: ready)
        XCTAssertEqual(fresh.data, elsewhere)
        XCTAssertFalse(fresh.canUndo)
    }

    /// P6-02: each edit saves the song's new count of notes and chords to check, and the card shows it at once.
    func testAnEditSavesTheNewCountToCheckAndTheCardShowsIt() async throws {
        let cloud = FakeCloud()
        let songs = model(cloud)
        songs.start()
        let sample = try XCTUnwrap(SampleSong.load())
        var ready = song("song-1", .ready)
        ready.flaggedCount = sample.data.flaggedCount
        cloud.send([ready])
        cloud.tabs["song-1"] = StoredTab(data: sample.data, chunking: TabChunking(starts: [0]))
        let editor = try await songs.editor(for: ready)
        let unsure = try XCTUnwrap(sample.data.guitar?.notes.first(where: \.isUnsure))
        XCTAssertEqual(songs.songs.first?.flaggedCount, 3)

        var confirmed = sample.data
        NoteEdits(instrument: .guitar).confirm(unsure.id, in: &confirmed)
        editor.change(to: confirmed)

        XCTAssertEqual(cloud.saved.last?.flaggedCount, 2)
        XCTAssertEqual(songs.songs.first?.flaggedCount, 2, "the card shows the new count at once")

        editor.undo()
        XCTAssertEqual(cloud.saved.last?.flaggedCount, 3, "undo saves the count back")
        XCTAssertEqual(songs.songs.first?.flaggedCount, 3)
    }

    func testAnUnfinishedUploadOfASongAlreadyFailedIsNotSent() async throws {
        let cloud = FakeCloud()
        cloud.failures = [.other]
        let first = model(cloud)
        await first.submit(try await draft())

        let reopened = model(cloud)
        reopened.start()
        cloud.send([song("song-1", .failed)])
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(cloud.calls.filter { $0 == "upload song-1" }.count, 1)
        XCTAssertTrue(reopened.pending.isEmpty)
        XCTAssertNil(reopened.uploads["song-1"])
    }

    func testRetryingAFailedSongSetsItProcessingBeforeSendingTheSameFile() async throws {
        let cloud = FakeCloud()
        let songs = model(cloud)
        let draft = try await draft()
        await songs.submit(draft)
        cloud.calls = []

        await songs.retryProcessing("song-1")

        XCTAssertEqual(cloud.calls, ["processing song-1", "upload song-1"])
        XCTAssertEqual(cloud.uploaded.last?.sha256, draft.audio.sha256)
        XCTAssertNil(songs.uploads["song-1"])
        XCTAssertTrue(songs.pending.isEmpty)
    }

    func testARetryTheServerDidNotTakeSendsNothing() async throws {
        let cloud = FakeCloud()
        let songs = model(cloud)
        await songs.submit(try await draft())
        cloud.calls = []
        cloud.retryFailure = .offline

        await songs.retryProcessing("song-1")

        XCTAssertEqual(cloud.calls, ["processing song-1"])
        XCTAssertEqual(songs.uploads["song-1"], .failed(.offline))
    }

    func testAFailedSongWithoutItsAudioCanOnlyBeDeleted() async throws {
        let cloud = FakeCloud()
        let songs = model(cloud)
        songs.start()
        await songs.submit(try await draft())
        try await store.delete(songID: "song-1")
        cloud.send([song("song-1", .failed), song("other", .ready)])
        try await waitUntil { songs.withoutAudio == ["song-1"] }

        cloud.calls = []
        await songs.retryProcessing("song-1")
        XCTAssertEqual(cloud.calls, [], "nothing to send, so the song is not set back to Processing")

        await songs.delete("song-1")
        XCTAssertEqual(cloud.calls, ["delete song-1"])
        XCTAssertTrue(songs.withoutAudio.isEmpty)
        XCTAssertFalse(songs.songs.contains { $0.id == "song-1" })
    }

    func testDeletingAFailedSongAlsoRemovesItsAudioFromThePhone() async throws {
        let cloud = FakeCloud()
        let songs = model(cloud)
        await songs.submit(try await draft())

        await songs.delete("song-1")

        let left = try await store.lookup(songID: "song-1")
        XCTAssertNil(left)
        XCTAssertTrue(songs.pending.isEmpty)
    }

    /// US-03: a rename shows at once and is written to the cloud, which keeps it after a relaunch.
    func testEditingDetailsShowsAtOnceAndWritesThemToTheCloud() throws {
        let cloud = FakeCloud()
        let songs = model(cloud)
        songs.start()
        cloud.send([song("song-1", .ready), song("song-2", .ready)])

        let details = try XCTUnwrap(SongDetailsEdit(title: "  Sunday riff ", artist: " Ana "))
        songs.editDetails(of: "song-1", to: details)

        XCTAssertEqual(cloud.calls, ["details song-1 Sunday riff Ana"])
        XCTAssertEqual(songs.songs.first?.title, "Sunday riff")
        XCTAssertEqual(songs.songs.first?.artist, "Ana")
        XCTAssertEqual(songs.songs.last?.title, "Riff", "only that song changes")

        songs.editDetails(of: "song-1", to: try XCTUnwrap(SongDetailsEdit(title: "Sunday riff", artist: "  ")))
        XCTAssertNil(songs.songs.first?.artist, "a blank artist removes it")
        XCTAssertEqual(cloud.calls.last, "details song-1 Sunday riff -")
    }

    /// US-03: delete removes the song from the list, from the cloud and its audio from this phone, for a Ready song too.
    func testDeletingAReadySongRemovesItEverywhere() async throws {
        let cloud = FakeCloud()
        let songs = model(cloud)
        songs.start()
        await songs.submit(try await draft())
        cloud.send([song("song-1", .ready), song("other", .ready)])
        cloud.calls = []

        await songs.delete("song-1")

        XCTAssertEqual(cloud.calls, ["delete song-1"])
        XCTAssertEqual(songs.songs.map(\.id), ["other"])
        let left = try await store.lookup(songID: "song-1")
        XCTAssertNil(left)
    }

    /// US-16: folders come live from the cloud, and a folder is made, renamed and counted.
    func testFoldersAreMadeRenamedAndCounted() throws {
        let cloud = FakeCloud()
        let songs = model(cloud)
        songs.start()
        XCTAssertTrue(cloud.watchingFolders)
        cloud.send([song("a", .ready, folder: "f9"), song("b", .ready, folder: "f9"), song("c", .ready)])
        cloud.sendFolders([SongFolder(id: "f9", name: "Worship Set")])
        XCTAssertEqual(songs.folders.map(\.name), ["Worship Set"])

        XCTAssertNil(songs.createFolder(named: "  "), "a folder needs a name")
        XCTAssertNil(songs.createFolder(named: String(repeating: "a", count: 61)), "at most 60 characters")
        XCTAssertNil(songs.createFolder(named: "worship set"), "two folders never share a name")
        let made = try XCTUnwrap(songs.createFolder(named: " Student: Maya "))
        XCTAssertEqual(songs.folders.map(\.name), ["Worship Set", "Student: Maya"])

        songs.renameFolder(made, to: "Student: Sam")
        songs.renameFolder(made, to: "Worship set")
        XCTAssertEqual(songs.folders.last?.name, "Student: Sam")
        XCTAssertEqual(cloud.calls, ["create folder f1 Student: Maya", "rename folder f1 Student: Sam"])

        XCTAssertEqual(songs.count(in: nil), 3)
        XCTAssertEqual(songs.count(in: "f9"), 2)
        XCTAssertEqual(songs.count(in: made), 0)

        songs.stop()
        XCTAssertFalse(cloud.watchingFolders)
    }

    /// US-16, DD-11: a song moves into one folder at a time and back out, and the counts follow.
    func testMovingASongChangesItsOneFolderAndTheCounts() {
        let cloud = FakeCloud()
        let songs = model(cloud)
        songs.start()
        cloud.send([song("a", .ready), song("b", .processing)])
        cloud.sendFolders([SongFolder(id: "f1", name: "Gigs"), SongFolder(id: "f2", name: "Practice")])

        songs.move("a", to: "f1")
        songs.move("a", to: "f2")
        songs.move("a", to: "f2")
        XCTAssertEqual(songs.count(in: "f1"), 0)
        XCTAssertEqual(songs.count(in: "f2"), 1)
        songs.move("a", to: nil)
        XCTAssertEqual(songs.count(in: "f2"), 0)
        XCTAssertEqual(songs.count(in: nil), 2)
        XCTAssertEqual(cloud.calls, ["move a to f1", "move a to f2", "move a to -"])
    }

    /// US-16: deleting a folder moves its songs back to All Songs and never deletes them.
    func testDeletingAFolderMovesItsSongsToAllSongs() {
        let cloud = FakeCloud()
        let songs = model(cloud)
        songs.start()
        cloud.send([song("a", .ready, folder: "f1"), song("b", .failed, folder: "f1"), song("c", .ready, folder: "f2")])
        cloud.sendFolders([SongFolder(id: "f1", name: "Gigs"), SongFolder(id: "f2", name: "Practice")])

        songs.deleteFolder("f1")

        XCTAssertEqual(cloud.calls, ["delete folder f1 moving a,b"])
        XCTAssertFalse(cloud.calls.contains { $0.hasPrefix("delete a") || $0.hasPrefix("delete b") })
        XCTAssertEqual(songs.songs.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(songs.songs.map(\.folderID), [nil, nil, "f2"])
        XCTAssertEqual(songs.folders.map(\.id), ["f2"])
        XCTAssertEqual(songs.count(in: nil), 3)
    }

    private func song(_ id: String, _ status: SongStatus, folder: String?) -> Song {
        var song = song(id, status)
        song.folderID = folder
        return song
    }

    private func song(_ id: String, _ status: SongStatus) -> Song {
        Song(id: id, title: "Riff", artist: nil, status: status, duration: 1, audioSha256: "", createdAt: Date())
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(condition())
    }
}

extension LocalAudioStore {
    fileprivate static func fingerprintOrNil(_ url: URL?) -> String? {
        url.flatMap { try? fingerprint(ofFileAt: $0) }
    }
}

@MainActor
private final class FakeCloud: SongCloud {
    var calls: [String] = []
    var failures: [UploadFailure] = []
    var uploaded: [StoredAudio] = []
    var onProgress: (() -> Void)?
    var progressChecks = 0
    var watching = false
    var retryFailure: UploadFailure?
    private var onChange: (@MainActor ([Song]) -> Void)?

    func createSong(_ draft: SongDraft, owner: String) {
        calls.append("create \(draft.audio.songID) \(draft.name)")
    }

    func upload(_ audio: StoredAudio, owner: String, progress: @escaping @MainActor (Double) -> Void)
        async throws(UploadFailure)
    {
        calls.append("upload \(audio.songID)")
        uploaded.append(audio)
        progress(0.5)
        if let onProgress {
            onProgress()
            progressChecks += 1
        }
        if !failures.isEmpty { throw failures.removeFirst() }
    }

    func retryProcessing(songID: String, owner: String) async throws(UploadFailure) {
        calls.append("processing \(songID)")
        if let retryFailure { throw retryFailure }
    }

    func updateDetails(_ details: SongDetailsEdit, songID: String, owner: String) {
        calls.append("details \(songID) \(details.title) \(details.artist ?? "-")")
    }

    func deleteSong(songID: String, owner: String) {
        calls.append("delete \(songID)")
    }

    var tabs: [String: StoredTab] = [:]
    var saved: [(songID: String, edits: [ChunkEdit], flaggedCount: Int)] = []

    func tab(songID: String, owner: String) async throws -> StoredTab {
        calls.append("tab \(owner) \(songID)")
        guard let tab = tabs[songID] else { throw TabChunkError.notReady }
        return tab
    }

    func saveTab(_ edits: [ChunkEdit], flaggedCount: Int, songID: String, owner: String) {
        saved.append((songID, edits, flaggedCount))
        if let tab = tabs[songID] { tabs[songID]?.data = tab.chunking.applying(edits, to: tab.data) }
    }

    func watchSongs(owner: String, onChange: @escaping @MainActor ([Song]) -> Void) -> SongWatch {
        watching = true
        self.onChange = onChange
        return Watch { [weak self] in self?.watching = false }
    }

    func send(_ songs: [Song]) { onChange?(songs) }

    private var onFolders: (@MainActor ([SongFolder]) -> Void)?
    var watchingFolders = false
    private var nextFolder = 0

    func watchFolders(owner: String, onChange: @escaping @MainActor ([SongFolder]) -> Void) -> SongWatch {
        watchingFolders = true
        onFolders = onChange
        return Watch { [weak self] in self?.watchingFolders = false }
    }

    func sendFolders(_ folders: [SongFolder]) { onFolders?(folders) }

    func createFolder(named name: String, owner: String) -> String {
        nextFolder += 1
        calls.append("create folder f\(nextFolder) \(name)")
        return "f\(nextFolder)"
    }

    func renameFolder(_ folderID: String, to name: String, owner: String) {
        calls.append("rename folder \(folderID) \(name)")
    }

    func deleteFolder(_ folderID: String, movingOut songIDs: [String], owner: String) {
        calls.append("delete folder \(folderID) moving \(songIDs.joined(separator: ","))")
    }

    func moveSong(_ songID: String, to folderID: String?, owner: String) {
        calls.append("move \(songID) to \(folderID ?? "-")")
    }

    // Artwork is tested on the stand-in cloud (`SongArtworkTests`).
    func uploadArtwork(_ jpeg: Data, songID: String, owner: String, updatedAt: Date) async throws(UploadFailure) {}
    func resetArtwork(songID: String, owner: String) {}
    func artwork(songID: String, owner: String) async throws -> Data { throw URLError(.fileDoesNotExist) }

    private final class Watch: SongWatch {
        let onStop: () -> Void
        init(onStop: @escaping () -> Void) { self.onStop = onStop }
        func stop() { onStop() }
    }
}

final class SongDetailsEditTests: XCTestCase {
    func testTheNameIsRequiredAndBothAreTrimmed() {
        XCTAssertNil(SongDetailsEdit(title: "   ", artist: "Ana"))
        let details = SongDetailsEdit(title: " Riff\n", artist: "  ")
        XCTAssertEqual(details?.title, "Riff")
        XCTAssertNil(details?.artist)
    }

    func testNamesOverTheStoredLimitAreRefused() {
        let limit = String(repeating: "a", count: SongDetailsEdit.maxLength)
        XCTAssertNotNil(SongDetailsEdit(title: limit, artist: limit))
        XCTAssertNil(SongDetailsEdit(title: limit + "a", artist: ""))
        XCTAssertNil(SongDetailsEdit(title: "Riff", artist: limit + "a"))
    }
}

final class AddedDateTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        return formatter.date(from: text)!
    }

    func testTodayYesterdayAndOlderDatesLikeTheDemo() {
        let now = date("2026-12-10T09:00:00")
        XCTAssertEqual(AddedDate.label(date("2026-12-10T00:05:00"), now: now, calendar: calendar), "Today")
        XCTAssertEqual(AddedDate.label(date("2026-12-09T23:55:00"), now: now, calendar: calendar), "Yesterday")
        XCTAssertEqual(AddedDate.label(date("2026-12-01T12:00:00"), now: now, calendar: calendar), "Dec 1")
        XCTAssertEqual(AddedDate.label(date("2025-11-30T12:00:00"), now: now, calendar: calendar), "Nov 30, 2025")
    }
}
