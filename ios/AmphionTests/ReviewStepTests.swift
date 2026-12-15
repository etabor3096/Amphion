import XCTest

@testable import Amphion

/// P3-04: the review step. A draft needs a name; artist and folder are optional; Cancel removes the audio (US-16, DD-12).
@MainActor
final class ReviewStepTests: XCTestCase {
    private var scratch: URL!
    private var store: LocalAudioStore!

    override func setUp() async throws {
        scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        store = LocalAudioStore(directory: scratch.appending(path: "store"))
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: scratch)
    }

    private let audio = StoredAudio(
        songID: "take-1", url: URL(filePath: "/tmp/take-1.wav"), sha256: "abc", duration: 12)

    func testASongWithoutANameCannotBeSubmitted() {
        XCTAssertNil(SongDraft(audio: audio, name: "", artist: "Someone", folderID: nil))
        XCTAssertNil(SongDraft(audio: audio, name: "   \n ", artist: "", folderID: nil), "Spaces are not a name")
    }

    func testArtistAndFolderAreOptional() throws {
        let draft = try XCTUnwrap(SongDraft(audio: audio, name: "Sunday morning idea", artist: "", folderID: nil))
        XCTAssertEqual(draft.name, "Sunday morning idea")
        XCTAssertNil(draft.artist)
        XCTAssertNil(draft.folderID, "No folder means All Songs (DD-11)")
    }

    func testNamesAreTrimmedAndKeptAsTyped() throws {
        let draft = try XCTUnwrap(SongDraft(audio: audio, name: "  My Girl ", artist: " The Temptations ", folderID: "f1"))
        XCTAssertEqual(draft.name, "My Girl")
        XCTAssertEqual(draft.artist, "The Temptations")
        XCTAssertEqual(draft.folderID, "f1")
    }

    func testCancelRemovesTheAudioFromThePhone() async throws {
        let model = AddSongModel(makeStore: { [store] in store! })
        let file = scratch.appending(path: "Take.wav")
        try TestAudio.writeWAV(to: file, seconds: 2, rate: 8_000)
        await model.importFile(at: file)
        let imported = try XCTUnwrap(model.imported)
        let storedBefore = await store.matches(songID: imported.audio.songID)
        XCTAssertTrue(storedBefore)

        await model.discardImported()

        XCTAssertNil(model.imported)
        XCTAssertNil(model.message)
        let found = try await store.lookup(songID: imported.audio.songID)
        XCTAssertNil(found)
    }

    func testSubmitHandsTheDraftOnAndKeepsTheAudioForUpload() async throws {
        let model = AddSongModel(makeStore: { [store] in store! })
        let file = scratch.appending(path: "Take.wav")
        try TestAudio.writeWAV(to: file, seconds: 2, rate: 8_000)
        await model.importFile(at: file)
        let imported = try XCTUnwrap(model.imported)
        let draft = try XCTUnwrap(SongDraft(audio: imported.audio, name: "Take", artist: "", folderID: nil))

        model.submit(draft)

        XCTAssertEqual(model.submitted, draft)
        XCTAssertNil(model.imported, "The review step is over")
        let stillThere = await store.matches(songID: imported.audio.songID)
        XCTAssertTrue(stillThere, "P3-05 uploads this file, so it stays")
    }

    func testADraftForSomeOtherAudioIsIgnored() async throws {
        let model = AddSongModel(makeStore: { [store] in store! })
        let file = scratch.appending(path: "Take.wav")
        try TestAudio.writeWAV(to: file, seconds: 2, rate: 8_000)
        await model.importFile(at: file)
        let stranger = try XCTUnwrap(SongDraft(audio: audio, name: "Other", artist: "", folderID: nil))

        model.submit(stranger)

        XCTAssertNil(model.submitted)
        XCTAssertNotNil(model.imported)
    }
}
