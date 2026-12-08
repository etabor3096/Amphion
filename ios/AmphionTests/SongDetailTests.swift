import XCTest

@testable import Amphion

final class SongDetailTests: XCTestCase {
    private func details(key: String?, bpm: Double?, tuning: Double?) -> [SongDetail] {
        SongDetail.all(
            for: TabData(
                schemaVersion: 1, audioSha256: "", duration: 1, key: key, bpm: bpm, tuningOffsetCents: tuning,
                beatsPerBar: nil, beats: [], downbeats: [], chords: [], guitar: nil, bass: nil))
    }

    func testKnownValues() {
        let all = details(key: "E minor", bpm: 95.7, tuning: -23.4)
        XCTAssertEqual(all.map(\.title), ["Key", "Tempo", "Tuning"])
        XCTAssertEqual(all.map(\.value), ["E minor", "96 BPM", "23 cents flat"])
    }

    func testMissingValuesAreUnknownNeverGuessed() {
        XCTAssertEqual(details(key: nil, bpm: nil, tuning: nil).map(\.value), ["Unknown", "Unknown", "Unknown"])
    }

    func testSmallOffsetsReadAsStandard() {
        XCTAssertEqual(details(key: nil, bpm: nil, tuning: 9.4)[2].value, "Standard")
        XCTAssertEqual(details(key: nil, bpm: nil, tuning: -9.4)[2].value, "Standard")
        XCTAssertEqual(details(key: nil, bpm: nil, tuning: 10)[2].value, "10 cents sharp")
    }

    /// POLICY.md: users never see machine-learning or internal words.
    func testExplanationsUsePlainWords() {
        let all = details(key: nil, bpm: nil, tuning: nil) + details(key: "G major", bpm: 90, tuning: 30)
        for detail in all {
            for word in ["model", "confidence", "stem", "separation", "MIDI", "pipeline"] {
                XCTAssertFalse(detail.explanation.localizedCaseInsensitiveContains(word), "\(detail.explanation)")
            }
        }
    }
}
