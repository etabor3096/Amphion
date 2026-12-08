import XCTest

@testable import Amphion

final class ChordEditsTests: XCTestCase {
    private func chord(_ id: String, _ name: String, confidence: Double? = nil) -> TabChord {
        TabChord(id: id, startTime: 0, endTime: 2, name: name, confidence: confidence, edited: false)
    }

    private func data(_ chords: [TabChord]) -> TabData {
        TabData(
            schemaVersion: 1, audioSha256: String(repeating: "a", count: 64), duration: 8, key: nil, bpm: nil,
            tuningOffsetCents: nil, beatsPerBar: 4, beats: [0, 0.5, 1, 1.5, 2], downbeats: [0, 2], chords: chords,
            guitar: nil, bass: nil)
    }

    func testPickingANameRenamesOnlyThatChordAndMarksItEdited() {
        var tab = data([chord("c0", "E"), chord("c1", "A")])

        ChordEdits.rename("c1", to: "C#m", in: &tab)

        XCTAssertEqual(tab.chords.map(\.name), ["E", "C#m"])
        XCTAssertEqual(tab.chords.map(\.edited), [false, true])
    }

    func testAPickedChordLosesItsMarker() {
        var tab = data([chord("c0", "E", confidence: 0.3)])
        XCTAssertTrue(tab.chords[0].isUnsure)

        ChordEdits.rename("c0", to: "Em", in: &tab)

        XCTAssertFalse(tab.chords[0].isUnsure)
    }

    func testPickingTheSameNameConfirmsTheChord() {
        var tab = data([chord("c0", "E", confidence: 0.3)])

        ChordEdits.rename("c0", to: "E", in: &tab)

        XCTAssertEqual(tab.chords[0].name, "E")
        XCTAssertFalse(tab.chords[0].isUnsure)
    }

    func testAChordWithoutAScoreIsNotFlagged() {
        XCTAssertFalse(chord("c0", "E").isUnsure)
    }

    func testANameTheTabFormatCannotHoldIsRefused() {
        var tab = data([chord("c0", "E")])

        for name in ["E7", "Hm", "", "e", "C##"] { ChordEdits.rename("c0", to: name, in: &tab) }

        XCTAssertEqual(tab.chords[0], chord("c0", "E"))
    }

    func testAnUnknownChordChangesNothing() {
        var tab = data([chord("c0", "E")])
        ChordEdits.rename("nope", to: "A", in: &tab)
        XCTAssertEqual(tab, data([chord("c0", "E")]))
    }

    func testThePickerOffersEveryMajorAndMinorChordOnce() {
        XCTAssertEqual(ChordNames.all.count, 24)
        XCTAssertEqual(Set(ChordNames.all).count, 24)
        XCTAssertTrue(ChordNames.all.allSatisfy(ChordNames.isAllowed))
    }

    func testTheChordLineShowsTheNewName() {
        var tab = data([chord("c0", "E")])
        ChordEdits.rename("c0", to: "F#m", in: &tab)
        let layout = TabLayout(data: tab, instrument: .guitar)
        XCTAssertEqual(layout.rows.flatMap(\.chords).map(\.name), ["F#m"])
    }
}
