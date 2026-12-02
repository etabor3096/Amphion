import UniformTypeIdentifiers
import XCTest

@testable import Amphion

/// P3-03: only MP3, M4A and WAV files up to 4:05 are kept (US-05, RC-07). The audio here is generated.
final class AudioImportTests: XCTestCase {
    private var scratch: URL!
    private var root: URL!
    private var store: LocalAudioStore!
    private var importer: AudioFileImporter!

    override func setUpWithError() throws {
        scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        root = scratch.appending(path: "store")
        store = LocalAudioStore(directory: root)
        importer = AudioFileImporter(store: store)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: scratch)
    }

    func testEachAcceptedTypeIsKeptUnchanged() async throws {
        for file in [try mp3("a.mp3", seconds: 2), try m4a("b.m4a", seconds: 2), try wav("c.wav", seconds: 2)] {
            let audio = try await importer.importFile(at: file)

            XCTAssertEqual(try Data(contentsOf: audio.url), try Data(contentsOf: file), file.lastPathComponent)
            XCTAssertEqual(audio.duration, 2, accuracy: 0.15, file.lastPathComponent)
            let matches = await store.matches(songID: audio.songID)
            XCTAssertTrue(matches, file.lastPathComponent)
        }
    }

    func testTheExtensionCanBeInCapitals() async throws {
        // Renamed afterwards, because AVAudioFile picks the format it writes from the extension.
        let m4aInCapitals = scratch.appending(path: "B.M4A")
        try FileManager.default.moveItem(at: m4a("source.m4a", seconds: 1), to: m4aInCapitals)

        for file in [try mp3("A.MP3", seconds: 1), m4aInCapitals, try wav("C.WAV", seconds: 1)] {
            let error = await rejection(of: file)
            XCTAssertNil(error, file.lastPathComponent)
        }
    }

    func testSongsOfExactlyFourMinutesFiveSecondsAreAccepted() async throws {
        let files = [
            try mp3("a.mp3", seconds: 245), try m4a("b.m4a", seconds: 245), try wav("c.wav", seconds: 245),
        ]
        for file in files {
            _ = try await importer.importFile(at: file)
        }
    }

    /// Real encoders' MP3s of a 4:05 song read up to 245.029 s at 44.1 kHz and 245.16 s at 8 kHz (see `SongLength`). One, five and six
    /// extra frames give 245.029, 245.133 and 245.159 s here.
    func testAnMP3PaddedPastFourMinutesFiveSecondsIsAccepted() async throws {
        for (extraFrames, length) in [(1, 245.029), (5, 245.133), (6, 245.159)] {
            let file = scratch.appending(path: "padded-\(extraFrames).mp3")
            try TestAudio.writeMP3(to: file, seconds: 245, extraFrames: extraFrames)

            let audio = try await importer.importFile(at: file)

            XCTAssertEqual(audio.duration, length, accuracy: 0.001)
        }
    }

    func testAVideoNamedAsAnM4AIsRejected() async throws {
        let video = scratch.appending(path: "clip.m4a")
        try await TestAudio.writeVideoWithSound(to: video, in: scratch)

        let error = await rejection(of: video)

        XCTAssertEqual(error, .unsupportedType)
        try assertNothingIsKept()
    }

    func testSongsOfFourAndAHalfMinutesAreRejectedAndNotKept() async throws {
        let files = [
            try mp3("a.mp3", seconds: 270), try m4a("b.m4a", seconds: 270), try wav("c.wav", seconds: 270),
        ]
        for file in files {
            guard case .tooLong(let duration) = await rejection(of: file) else {
                XCTFail("\(file.lastPathComponent) should be too long")
                continue
            }
            XCTAssertEqual(duration, 270, accuracy: 0.15, file.lastPathComponent)
        }
        try assertNothingIsKept()
    }

    func testASongJustOverTheAllowanceIsRejected() async throws {
        let file = try wav("a.wav", seconds: 245.3)

        let error = await rejection(of: file)

        guard case .tooLong = error else { return XCTFail("Expected too long, got \(String(describing: error))") }
        try assertNothingIsKept()
    }

    func testOtherTypesAreRejected() async throws {
        let pdf = try file("sheet.pdf", holding: "%PDF-1.4\n%%EOF\n")
        // Real audio under a name that isn't accepted.
        let aiff = try wav("take.aiff", seconds: 1)
        let noExtension = try wav("take", seconds: 1)

        for file in [pdf, aiff, noExtension] {
            let error = await rejection(of: file)
            XCTAssertEqual(error, .unsupportedType, file.lastPathComponent)
        }
        try assertNothingIsKept()
    }

    func testAnAcceptedNameDoesNotLetOtherContentsThrough() async throws {
        var files: [URL] = []
        for name in ["a.mp3", "b.m4a", "c.wav"] {
            files.append(try file("pdf-" + name, holding: "%PDF-1.4\n%%EOF\n"))
            files.append(try file("empty-" + name, holding: ""))
        }
        // Each is a valid audio file of one type under another type's name.
        files.append(try wav("wav-inside.mp3", seconds: 1))
        files.append(try wav("wav-inside.m4a", seconds: 1))
        files.append(try mp3("mp3-inside.wav", seconds: 1))
        files.append(try mp3("mp3-inside.m4a", seconds: 1))
        for name in ["m4a-inside.mp3", "m4a-inside.wav"] {
            let url = scratch.appending(path: name)
            try FileManager.default.copyItem(at: m4a("source-\(name).m4a", seconds: 1), to: url)
            files.append(url)
        }

        for file in files {
            let error = await rejection(of: file)
            XCTAssertEqual(error, .unsupportedType, file.lastPathComponent)
        }
        try assertNothingIsKept()
    }

    func testAWAVHeaderWithNoAudioIsRejected() async throws {
        let damaged = try file("damaged.wav", holding: "RIFF1234WAVEnot really")

        let error = await rejection(of: damaged)

        XCTAssertEqual(error, .unsupportedType)
        try assertNothingIsKept()
    }

    func testAFileThatCannotBeReadIsNotCalledUnsupported() async throws {
        let error = await rejection(of: scratch.appending(path: "gone.wav"))

        XCTAssertEqual(error, .couldNotAdd)
    }

    func testThePickerOffersEachAcceptedType() throws {
        for type in AudioFileType.allCases {
            let named = try XCTUnwrap(UTType(filenameExtension: type.rawValue))
            XCTAssertTrue(named.conforms(to: type.contentType), type.rawValue)
        }
        let offered = AudioFileType.allCases.map(\.contentType)
        for other in [UTType.pdf, .aiff, .mpeg4Movie, .plainText] {
            XCTAssertFalse(offered.contains { other.conforms(to: $0) }, other.identifier)
        }
    }

    func testRejectionsNameTheTypesAndTheLimit() {
        for error in [AudioImportError.unsupportedType, .tooLong(duration: 270)] {
            for text in ["MP3", "M4A", "WAV", "4:05"] {
                XCTAssertTrue(error.message.contains(text), "\(error.message) should say \(text)")
            }
        }
    }

    func testTheTooLongMessageNeverShowsTheLimit() {
        XCTAssertTrue(AudioImportError.tooLong(duration: 270.05).message.contains("4:30"))
        XCTAssertTrue(AudioImportError.tooLong(duration: 245.3).message.contains("4:06"))
    }

    @MainActor
    func testAddSongKeepsOnlyTheLastAcceptedFile() async throws {
        let model = makeModel()

        await model.importFile(at: try wav("First take.wav", seconds: 2))
        let first = try XCTUnwrap(model.imported)
        XCTAssertEqual(model.outcome, .added)
        XCTAssertEqual(model.message, "First take (0:02) is saved on this iPhone.")

        await model.importFile(at: try wav("long.wav", seconds: 270))
        XCTAssertEqual(model.outcome, .rejected(.tooLong(duration: 270)))
        XCTAssertEqual(model.imported, first, "A rejected file doesn't replace the accepted one")
        let firstStillMatches = await store.matches(songID: first.audio.songID)
        XCTAssertTrue(firstStillMatches)

        await model.importFile(at: try wav("Second take.wav", seconds: 3))
        let second = try XCTUnwrap(model.imported)
        XCTAssertEqual(second.name, "Second take")
        let firstKept = try await store.lookup(songID: first.audio.songID)
        let secondMatches = await store.matches(songID: second.audio.songID)
        XCTAssertNil(firstKept)
        XCTAssertTrue(secondMatches)
    }

    @MainActor
    func testAddSongClearsTheMessageForANewPick() async throws {
        let model = makeModel()
        model.pickingFailed()
        XCTAssertEqual(model.message, AudioImportError.couldNotAdd.message)

        model.clearMessage()

        XCTAssertNil(model.message)
    }

    @MainActor
    func testAStoreThatCannotBeMadeIsReported() async throws {
        let model = AddSongModel { throw CocoaError(.fileWriteOutOfSpace) }

        await model.importFile(at: try wav("take.wav", seconds: 1))

        XCTAssertEqual(model.outcome, .rejected(.couldNotAdd))
    }

    @MainActor
    private func makeModel() -> AddSongModel {
        let store: LocalAudioStore = store
        return AddSongModel { store }
    }

    private func rejection(of url: URL) async -> AudioImportError? {
        do {
            _ = try await importer.importFile(at: url)
            return nil
        } catch {
            return error as? AudioImportError
        }
    }

    private func assertNothingIsKept(line: UInt = #line) throws {
        let kept = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        XCTAssertEqual(kept, [], line: line)
    }

    private func mp3(_ name: String, seconds: Double) throws -> URL {
        let url = scratch.appending(path: name)
        try TestAudio.writeMP3(to: url, seconds: seconds)
        return url
    }

    private func m4a(_ name: String, seconds: Double) throws -> URL {
        let url = scratch.appending(path: name)
        try TestAudio.writeAAC(to: url, seconds: seconds)
        return url
    }

    private func wav(_ name: String, seconds: Double) throws -> URL {
        let url = scratch.appending(path: name)
        // A low rate keeps the 4-minute files small.
        try TestAudio.writeWAV(to: url, seconds: seconds, rate: 8_000)
        return url
    }

    private func file(_ name: String, holding text: String) throws -> URL {
        let url = scratch.appending(path: name)
        try Data(text.utf8).write(to: url)
        return url
    }
}
