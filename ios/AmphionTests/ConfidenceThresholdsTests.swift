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
}
