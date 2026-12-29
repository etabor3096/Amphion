import XCTest

@testable import Amphion

/// The app's "?" thresholds must be the service's (`pipeline/confidence.json`, P6-01), so the markers the app shows add up
/// to the song's `flaggedCount`.
final class ConfidenceThresholdsTests: XCTestCase {
    private struct Config: Decodable {
        let noteThreshold: Double
        let chordThreshold: Double
    }

    func testTheAppUsesThePipelineThresholds() throws {
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // AmphionTests
            .deletingLastPathComponent()  // ios
            .deletingLastPathComponent()
        let data = try Data(contentsOf: repo.appendingPathComponent("pipeline/confidence.json"))
        let config = try JSONDecoder().decode(Config.self, from: data)

        XCTAssertEqual(LowConfidence.note, config.noteThreshold)
        XCTAssertEqual(LowConfidence.chord, config.chordThreshold)
    }

    func testANoteOrChordAtTheThresholdIsNotFlagged() {
        let note = TabNote(
            id: "n", startTime: 0, duration: 1, string: 1, fret: 0, pitch: 64, confidence: LowConfidence.note,
            edited: false)
        let chord = TabChord(id: "c", startTime: 0, endTime: 1, name: "E", confidence: LowConfidence.chord, edited: false)
        XCTAssertFalse(note.isUnsure)
        XCTAssertFalse(chord.isUnsure)
    }

    // The count the Library card shows as "N notes to check" (P6-02): the service's `flagged_count`.

    private func note(_ id: String, _ confidence: Double, edited: Bool = false) -> TabNote {
        TabNote(id: id, startTime: 0, duration: 1, string: 1, fret: 0, pitch: 64, confidence: confidence, edited: edited)
    }

    private func chord(_ id: String, _ confidence: Double?, edited: Bool = false) -> TabChord {
        TabChord(id: id, startTime: 0, endTime: 1, name: "E", confidence: confidence, edited: edited)
    }

    private func tab(guitar: [TabNote]?, bass: [TabNote]?, chords: [TabChord]) -> TabData {
        TabData(
            schemaVersion: 1, audioSha256: String(repeating: "a", count: 64), duration: 8, key: nil, bpm: nil,
            tuningOffsetCents: nil, beatsPerBar: 4, beats: [], downbeats: [], chords: chords,
            guitar: guitar.map(InstrumentTab.init), bass: bass.map(InstrumentTab.init))
    }

    func testNothingFlaggedCountsZero() {
        let data = tab(guitar: [note("g", 0.9)], bass: [note("b", 0.6)], chords: [chord("c", 0.8)])
        XCTAssertEqual(data.flaggedCount, 0)
        XCTAssertEqual(tab(guitar: nil, bass: nil, chords: []).flaggedCount, 0, "no parts found")
    }

    func testCountsUnsureNotesInBothPartsAndUnsureChords() {
        let data = tab(
            guitar: [note("g1", 0.1), note("g2", 0.54), note("g3", 0.9)],
            bass: [note("b1", 0.2), note("b2", 0.55)],
            chords: [chord("c1", 0.5), chord("c2", 0.75), chord("c3", 0.9)])
        XCTAssertEqual(data.flaggedCount, 4, "2 guitar notes, 1 bass note and 1 chord")
    }

    func testEditedNotesAndChordsAreNotCounted() {
        let data = tab(
            guitar: [note("g1", 0.1, edited: true), note("g2", 0.1)], bass: [note("b1", 0.2, edited: true)],
            chords: [chord("c1", 0.5, edited: true)])
        XCTAssertEqual(data.flaggedCount, 1)
    }

    func testChordsWithNoScoreAreNotCounted() {
        let data = tab(guitar: [], bass: nil, chords: [chord("c1", nil), chord("c2", nil), chord("c3", 0.1)])
        XCTAssertEqual(data.flaggedCount, 1)
    }

    func testTheSampleSongCountsItsThreeUnsureNotes() throws {
        XCTAssertEqual(try XCTUnwrap(SampleSong.load()).data.flaggedCount, 3)
    }
}
