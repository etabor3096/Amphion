import AVFoundation
import CryptoKit
import XCTest

@testable import Amphion

/// P3-01: the stored copy is the exact file (RC-19, rule A4). The audio here is generated, not a real recording.
final class LocalAudioStoreTests: XCTestCase {
    private var scratch: URL!
    private var root: URL!
    private var store: LocalAudioStore!

    override func setUpWithError() throws {
        scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        root = scratch.appending(path: "store")
        store = LocalAudioStore(directory: root)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: scratch)
    }

    func testStoredFileHasTheOriginalFilesBytesAndHash() async throws {
        // Over 1 MB, so the fingerprint is read in more than one piece.
        let original = try makeWAV(named: "take.wav", seconds: 8)
        let bytes = try Data(contentsOf: original)

        let stored = try await store.store(fileAt: original, songID: "song-1")

        XCTAssertEqual(try Data(contentsOf: stored.url), bytes)
        XCTAssertEqual(stored.sha256, hex(SHA256.hash(data: bytes)))
        XCTAssertEqual(stored.url.pathExtension, "wav")
        XCTAssertEqual(try Data(contentsOf: original), bytes, "The original is left alone")
    }

    func testFingerprintIsLowercaseHexSHA256() throws {
        let file = scratch.appending(path: "abc")
        try Data("abc".utf8).write(to: file)

        XCTAssertEqual(
            try LocalAudioStore.fingerprint(ofFileAt: file),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    func testRecordsTheDecodedDuration() async throws {
        let stored = try await store.store(fileAt: makeWAV(named: "take.wav", seconds: 2.5), songID: "song-1")

        XCTAssertEqual(stored.duration, 2.5, accuracy: 0.001)
    }

    func testCompressedAudioIsKeptUnchanged() async throws {
        let original = scratch.appending(path: "take.m4a")
        try writeAAC(to: original, seconds: 2)
        let bytes = try Data(contentsOf: original)

        let stored = try await store.store(fileAt: original, songID: "song-1")

        XCTAssertEqual(try Data(contentsOf: stored.url), bytes)
        XCTAssertEqual(stored.url.pathExtension, "m4a")
        // AAC pads the audio by a few thousand samples at most.
        XCTAssertEqual(stored.duration, 2, accuracy: 0.15)
    }

    func testLookupBySongIDFindsTheSameAudioFromANewStore() async throws {
        let first = try await store.store(fileAt: makeWAV(named: "one.wav", seconds: 1), songID: "song-1")
        let second = try await store.store(fileAt: makeWAV(named: "two.wav", seconds: 2), songID: "song-2")

        let reopened = LocalAudioStore(directory: root)

        let foundFirst = try await reopened.lookup(songID: "song-1")
        let foundSecond = try await reopened.lookup(songID: "song-2")
        let unknown = try await reopened.lookup(songID: "song-3")
        XCTAssertEqual(foundFirst, first)
        XCTAssertEqual(foundSecond, second)
        XCTAssertNil(unknown)
    }

    func testAnUnchangedFileMatches() async throws {
        let stored = try await store.store(fileAt: makeWAV(named: "take.wav", seconds: 1), songID: "song-1")

        let matches = await store.matches(songID: "song-1")
        let matchesExpected = await store.matches(songID: "song-1", sha256: stored.sha256)
        XCTAssertTrue(matches)
        XCTAssertTrue(matchesExpected)
    }

    func testADifferentExpectedFingerprintDoesNotMatch() async throws {
        try await store.store(fileAt: makeWAV(named: "take.wav", seconds: 1), songID: "song-1")

        let matches = await store.matches(songID: "song-1", sha256: String(repeating: "0", count: 64))

        XCTAssertFalse(matches)
    }

    func testAChangedFileDoesNotMatch() async throws {
        let stored = try await store.store(fileAt: makeWAV(named: "take.wav", seconds: 1), songID: "song-1")
        // One byte differs and the length is the same.
        var bytes = try Data(contentsOf: stored.url)
        bytes[bytes.count - 1] ^= 1
        try bytes.write(to: stored.url)

        let matches = await store.matches(songID: "song-1")
        let matchesExpected = await store.matches(songID: "song-1", sha256: stored.sha256)
        XCTAssertFalse(matches)
        XCTAssertFalse(matchesExpected)
    }

    func testAMissingFileDoesNotMatch() async throws {
        let stored = try await store.store(fileAt: makeWAV(named: "take.wav", seconds: 1), songID: "song-1")
        try FileManager.default.removeItem(at: stored.url)

        let matches = await store.matches(songID: "song-1")
        let neverStored = await store.matches(songID: "song-2")
        XCTAssertFalse(matches)
        XCTAssertFalse(neverStored)
    }

    func testADamagedRecordDoesNotMatchAndCanBeDeleted() async throws {
        let stored = try await store.store(fileAt: makeWAV(named: "take.wav", seconds: 1), songID: "song-1")
        let record = stored.url.deletingLastPathComponent().appending(path: "record.json")
        try Data("not a record".utf8).write(to: record)

        let matches = await store.matches(songID: "song-1")
        XCTAssertFalse(matches)

        try await store.delete(songID: "song-1")
        XCTAssertFalse(FileManager.default.fileExists(atPath: stored.url.path))
    }

    func testDeleteRemovesOnlyThatSong() async throws {
        let first = try await store.store(fileAt: makeWAV(named: "one.wav", seconds: 1), songID: "song-1")
        try await store.store(fileAt: makeWAV(named: "two.wav", seconds: 1), songID: "song-2")

        try await store.delete(songID: "song-1")
        try await store.delete(songID: "song-1")

        let deleted = try await store.lookup(songID: "song-1")
        let deletedMatches = await store.matches(songID: "song-1")
        let otherMatches = await store.matches(songID: "song-2")
        XCTAssertNil(deleted)
        XCTAssertFalse(deletedMatches)
        XCTAssertTrue(otherMatches)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.url.deletingLastPathComponent().path))
    }

    func testStoringASongTwiceKeepsTheFirstFile() async throws {
        let first = try await store.store(fileAt: makeWAV(named: "one.wav", seconds: 1), songID: "song-1")
        let other = try makeWAV(named: "two.wav", seconds: 2)

        await assertThrows(.alreadyStored) { try await self.store.store(fileAt: other, songID: "song-1") }

        let kept = try await store.lookup(songID: "song-1")
        let matches = await store.matches(songID: "song-1")
        XCTAssertEqual(kept, first)
        XCTAssertTrue(matches)
    }

    func testAFileThatIsNotAudioStoresNothing() async throws {
        let file = scratch.appending(path: "notes.wav")
        try Data("not audio".utf8).write(to: file)

        await assertThrows(.unreadableAudio) { try await self.store.store(fileAt: file, songID: "song-1") }

        let found = try await store.lookup(songID: "song-1")
        XCTAssertNil(found)
    }

    func testAMissingSourceStoresNothing() async throws {
        do {
            try await store.store(fileAt: scratch.appending(path: "gone.wav"), songID: "song-1")
            XCTFail("Storing a file that isn't there must fail")
        } catch {}

        let found = try await store.lookup(songID: "song-1")
        XCTAssertNil(found)
    }

    func testALinkIsStoredAsTheAudioItPointsTo() async throws {
        let original = try makeWAV(named: "take.wav", seconds: 1)
        let link = scratch.appending(path: "link.wav")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: original)

        let stored = try await store.store(fileAt: link, songID: "song-1")
        try FileManager.default.removeItem(at: original)

        let matches = await store.matches(songID: "song-1")
        XCTAssertTrue(matches)
        XCTAssertEqual(try stored.url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink, false)
    }

    func testSongIDsThatCouldLeaveTheStoreAreRefused() async throws {
        let audio = try makeWAV(named: "take.wav", seconds: 1)

        for songID in ["", ".", "..", "../outside", "a/b", String(repeating: "a", count: 129)] {
            await assertThrows(.invalidSongID) { try await self.store.store(fileAt: audio, songID: songID) }
            await assertThrows(.invalidSongID) { try await self.store.delete(songID: songID) }
            let matches = await store.matches(songID: songID)
            XCTAssertFalse(matches)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: audio.path))
    }

    func testStoreIsExcludedFromBackups() async throws {
        try await store.store(fileAt: makeWAV(named: "take.wav", seconds: 1), songID: "song-1")

        // A new URL, so the value is read from disk and not from a cache.
        let values = try URL(filePath: root.path).resourceValues(forKeys: [.isExcludedFromBackupKey])

        XCTAssertEqual(values.isExcludedFromBackup, true)
    }

    func testDefaultStoreIsInApplicationSupport() throws {
        let directory = try LocalAudioStore.defaultDirectory()

        XCTAssertEqual(directory.deletingLastPathComponent().lastPathComponent, "Application Support")
    }

    private func assertThrows(
        _ expected: LocalAudioStoreError, line: UInt = #line, _ work: () async throws -> some Any
    ) async {
        do {
            _ = try await work()
            XCTFail("Expected \(expected)", line: line)
        } catch {
            XCTAssertEqual(error as? LocalAudioStoreError, expected, line: line)
        }
    }

    private func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Silence encoded as AAC. The file is finished when this returns and `file` is released.
    private func writeAAC(to url: URL, seconds: Double) throws {
        let file = try AVAudioFile(
            forWriting: url,
            settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100.0, AVNumberOfChannelsKey: 1])
        let frames = AVAudioFrameCount(seconds * 44_100)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
        buffer.frameLength = frames
        try file.write(from: buffer)
    }

    /// A mono 16-bit WAV file holding a quiet ramp.
    private func makeWAV(named name: String, seconds: Double) throws -> URL {
        let rate = 44_100
        let frames = Int(seconds * Double(rate))
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        append(UInt32(36 + frames * 2))
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(UInt32(frames * 2))
        for frame in 0..<frames {
            append(Int16(frame % 200))
        }
        let url = scratch.appending(path: name)
        try data.write(to: url)
        return url
    }
}
