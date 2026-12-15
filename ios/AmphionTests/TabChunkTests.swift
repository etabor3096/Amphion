import FirebaseFirestore
import XCTest

@testable import Amphion

/// The stored tab format (P4-03, `firebase/SCHEMA.md`). `Fixtures/sample-song-firestore.json` is exactly what the processing
/// function stores for the sample song: `pipeline/function/emulator_tests/test_results.py` checks it against the emulator.
final class TabChunkTests: XCTestCase {
    struct Stored {
        let song: [String: Any]
        let tabs: [String: [String: Any]]
    }

    static func stored() throws -> Stored {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "sample-song-firestore", withExtension: "json"))
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return Stored(
            song: try XCTUnwrap(json["song"] as? [String: Any]),
            tabs: try XCTUnwrap(json["tabs"] as? [String: [String: Any]]))
    }

    static func sample() throws -> TabData {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "sample-song", withExtension: "json"))
        return try TabData.decode(Data(contentsOf: url))
    }

    private func decoded() throws -> (SongResult, [TabChunk], String) {
        let stored = try Self.stored()
        let decoder = Firestore.Decoder()
        let result = try decoder.decode(SongResult.self, from: stored.song)
        let chunks = try stored.tabs.values.map { try decoder.decode(TabChunk.self, from: $0) }
        return (result, chunks, try XCTUnwrap(stored.song["audioSha256"] as? String))
    }

    func testTheStoredChunksJoinBackIntoTheTabTheAnalysisWrote() throws {
        let (result, chunks, sha256) = try decoded()

        XCTAssertEqual(result.status, .ready)
        XCTAssertEqual(result.parts, [.guitar, .bass])
        XCTAssertEqual(Set(chunks.map(\.documentID)), ["guitar_0", "bass_0", "chords_0"])
        XCTAssertEqual(try TabData(result: result, chunks: chunks, audioSha256: sha256), try Self.sample())
    }

    func testAPartThatWasNotFoundComesBackAsNotFound() throws {
        let (result, chunks, sha256) = try decoded()
        let withoutBass = SongResult(
            status: .ready, schemaVersion: 1, key: result.key, bpm: result.bpm,
            tuningOffsetCents: result.tuningOffsetCents, beatsPerBar: result.beatsPerBar, chunkCount: 1, parts: [.guitar])

        let tab = try TabData(result: withoutBass, chunks: chunks.filter { $0.part != .bass }, audioSha256: sha256)

        XCTAssertNil(tab.bass)
        XCTAssertNotNil(tab.guitar)
    }

    func testAMissingChunkIsRefusedRatherThanShownPartly() throws {
        let (result, chunks, sha256) = try decoded()

        XCTAssertThrowsError(
            try TabData(result: result, chunks: chunks.filter { $0.part != .guitar }, audioSha256: sha256)
        ) { error in
            XCTAssertEqual(error as? TabChunkError, .missingChunk("guitar_0"))
        }
    }

    func testASongThatIsNotReadyOrFromANewerFormatIsRefused() throws {
        let (result, chunks, sha256) = try decoded()
        func copy(status: SongStatus = .ready, version: Int = 1) -> SongResult {
            SongResult(
                status: status, schemaVersion: version, key: result.key, bpm: result.bpm,
                tuningOffsetCents: result.tuningOffsetCents, beatsPerBar: result.beatsPerBar,
                chunkCount: result.chunkCount, parts: result.parts)
        }

        XCTAssertThrowsError(try TabData(result: copy(status: .processing), chunks: chunks, audioSha256: sha256)) {
            XCTAssertEqual($0 as? TabChunkError, .notReady)
        }
        XCTAssertThrowsError(try TabData(result: copy(version: 2), chunks: chunks, audioSha256: sha256)) {
            XCTAssertEqual($0 as? TabChunkError, .unsupportedVersion(2))
        }
    }

    func testUnknownDetailsDecodeAsNil() throws {
        var song = try Self.stored().song
        song["key"] = NSNull()
        song["bpm"] = NSNull()
        song["tuningOffsetCents"] = NSNull()

        let result = try Firestore.Decoder().decode(SongResult.self, from: song)

        XCTAssertNil(result.key)
        XCTAssertNil(result.bpm)
        XCTAssertNil(result.tuningOffsetCents)
    }
}
