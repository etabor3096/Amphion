import XCTest

@testable import Amphion

final class TabLayoutTests: XCTestCase {
    private func note(_ id: String, at time: Double, string: Int? = 1, fret: Int? = 0, pitch: Int = 64) -> TabNote {
        TabNote(
            id: id, startTime: time, duration: 0.4, string: string, fret: fret, pitch: pitch, confidence: 0.9,
            edited: false)
    }

    private func data(
        duration: Double = 8, downbeats: [Double] = [0, 2, 4, 6], notes: [TabNote] = [], chords: [TabChord] = []
    ) -> TabData {
        TabData(
            schemaVersion: 1, audioSha256: String(repeating: "a", count: 64), duration: duration, key: nil, bpm: nil,
            tuningOffsetCents: nil, beatsPerBar: 4, beats: downbeats, downbeats: downbeats, chords: chords,
            guitar: InstrumentTab(notes: notes), bass: nil)
    }

    func testReadsTheRealPipelinesOutput() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "cli-output", withExtension: "json"))
        let tab = try TabData.decode(Data(contentsOf: url))

        XCTAssertEqual(tab.key, "G major")
        XCTAssertEqual(tab.beatsPerBar, 4)
        XCTAssertEqual(tab.chords.map(\.name).prefix(4), ["G", "Em", "C", "D"])
        let guitar = try XCTUnwrap(tab.guitar)
        XCTAssertTrue(guitar.notes.contains { $0.string == nil && $0.fret == nil }, "Unplaced notes are kept")

        let layout = TabLayout(data: tab, instrument: .guitar)
        let drawn = layout.rows.flatMap(\.columns).flatMap(\.notes)
        XCTAssertEqual(drawn.count, guitar.notes.count { $0.string != nil }, "Every placed note is drawn once")
        XCTAssertEqual(layout.rows.flatMap(\.chords).count, tab.chords.count)
    }

    private func fixtureLayout() throws -> (TabData, TabLayout) {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "cli-output", withExtension: "json"))
        let tab = try TabData.decode(Data(contentsOf: url))
        return (tab, TabLayout(data: tab, instrument: .guitar))
    }

    /// The pipeline hears some chord changes a few hundredths of a second before the bar line they belong to.
    func testChordsSitInTheBarTheyStart() throws {
        let (tab, layout) = try fixtureLayout()
        let chordsByBar = layout.rows.flatMap { row in
            row.bars.map { bar in
                row.chords.filter { $0.startTime >= bar.start && $0.startTime < bar.end }.map(\.name)
            }
        }

        XCTAssertEqual(chordsByBar.prefix(8), [["G"], ["Em"], ["C"], ["D"], ["G"], ["Em"], ["C"], ["D"]])
        XCTAssertEqual(tab.chords[2].startTime, 5.2, "The stored time is not changed")
    }

    /// A snapshot of the whole layout of the real pipeline output: bar numbers, chords and string:fret by bar.
    func testSnapshotOfTheFixtureSong() throws {
        let (_, layout) = try fixtureLayout()
        let drawn = layout.rows.flatMap { row in
            row.bars.map { bar in
                let inBar = { (time: Double) in time >= bar.start && time < bar.end }
                let chords = row.chords.filter { inBar($0.startTime) }.map(\.name).joined(separator: " ")
                let notes = row.columns.filter { inBar($0.time) }
                    .map { column in
                        column.notes.map { "\($0.string ?? 0):\($0.fret ?? -1)" }.joined(separator: "+")
                    }
                    .joined(separator: " ")
                return "\(bar.number.map(String.init) ?? "-") [\(chords)] \(notes)"
            }
        }

        XCTAssertEqual(drawn.joined(separator: "\n"), Self.fixtureSnapshot)
    }

    private static let fixtureSnapshot = [
        "1 [G] 1:3 5:2+6:3",
        "2 [Em] 5:2",
        "3 [C] 4:2 5:3 6:3 5:3",
        "4 [D] 5:0 1:5",
        "5 [G] 6:3 2:0",
        "6 [Em] ",
        "7 [C] 4:2 6:3 5:3 4:2",
        "8 [D] 5:0 3:2 5:0",
        "9 [] 3:2",
    ].joined(separator: "\n")

    func testRefusesAnotherSchemaVersion() {
        let json = Data(#"{"schemaVersion": 2}"#.utf8)
        XCTAssertThrowsError(try TabData.decode(json)) {
            XCTAssertEqual($0 as? TabDataError, .unsupportedVersion(2))
        }
    }

    func testBarsComeFromTheDownbeatsTwoToARow() {
        let layout = TabLayout(data: data(), instrument: .guitar)

        XCTAssertEqual(layout.barsPerRow, 2)
        XCTAssertEqual(layout.rows.count, 2)
        XCTAssertEqual(layout.rows.flatMap(\.bars).map(\.number), [1, 2, 3, 4])
        XCTAssertEqual(layout.rows[1].start, 4)
        XCTAssertEqual(layout.rows[1].end, 8)
    }

    func testNotesAndChordsLandInTheirBars() {
        let chord = TabChord(id: "c", startTime: 4, endTime: 8, name: "Em", confidence: nil, edited: false)
        let layout = TabLayout(
            data: data(notes: [note("a", at: 0.5), note("b", at: 4)], chords: [chord]), instrument: .guitar)

        XCTAssertEqual(layout.rows[0].columns.map(\.time), [0.5])
        XCTAssertEqual(layout.rows[1].columns.map(\.time), [4])
        XCTAssertEqual(layout.rows[1].chords, [chord])
        XCTAssertEqual(layout.x(of: chord.startTime, in: layout.rows[1]), TabLayout.barInset / 2, accuracy: 1e-9)
    }

    func testNotesStartingTogetherShareAColumn() {
        let notes = [
            note("a", at: 1.0, string: 1), note("b", at: 1.02, string: 2), note("c", at: 1.04, string: 3),
            note("d", at: 1.2, string: 4),
        ]
        let columns = TabLayout(data: data(notes: notes), instrument: .guitar).rows[0].columns

        XCTAssertEqual(columns.map { $0.notes.count }, [3, 1])
    }

    func testTwoQuickNotesOnOneStringStaySeparate() {
        let notes = [note("a", at: 1.0, fret: 2), note("b", at: 1.03, fret: 4)]
        XCTAssertEqual(TabLayout(data: data(notes: notes), instrument: .guitar).rows[0].columns.count, 2)
    }

    func testPositionAndTimeAreReverses() {
        let layout = TabLayout(data: data(), instrument: .guitar)
        let row = layout.rows[1]
        for time in [4.0, 4.5, 5.99, 6.0, 7.25, 8.0] {
            XCTAssertEqual(layout.time(atX: layout.x(of: time, in: row), in: row), time, accuracy: 1e-9)
        }
    }

    func testRowAtATime() {
        let layout = TabLayout(data: data(), instrument: .guitar)
        XCTAssertEqual(layout.rowIndex(at: -1), 0)
        XCTAssertEqual(layout.rowIndex(at: 3.999), 0)
        XCTAssertEqual(layout.rowIndex(at: 4), 1)
        XCTAssertEqual(layout.rowIndex(at: 100), 1)
    }

    func testNotesBeforeTheFirstDownbeatGetTheirOwnBar() {
        let layout = TabLayout(
            data: data(duration: 10, downbeats: [4, 6, 8], notes: [note("intro", at: 1)]), instrument: .guitar)
        let bars = layout.rows.flatMap(\.bars)

        XCTAssertEqual(bars.map(\.number), [nil, nil, 1, 2, 3])
        XCTAssertEqual(bars[0].start, 0)
        XCTAssertEqual(bars[2].start, 4)
    }

    func testALongStretchAfterTheLastDownbeatIsCutUp() {
        let bars = TabLayout(data: data(duration: 12, downbeats: [0, 2, 4]), instrument: .guitar).rows.flatMap(\.bars)

        XCTAssertEqual(bars.map(\.number), [1, 2, 3, nil, nil, nil])
        XCTAssertEqual(bars.last?.end, 12)
    }

    func testASongWithNoBarsStillShowsItsNotes() {
        let layout = TabLayout(data: data(downbeats: [], notes: [note("a", at: 7)]), instrument: .guitar)

        XCTAssertTrue(layout.rows.flatMap(\.bars).allSatisfy { $0.number == nil })
        XCTAssertEqual(layout.rows.flatMap(\.columns).count, 1)
    }

    func testABusySongGetsOneBarARow() {
        let notes = (0..<64).map { note("n\($0)", at: Double($0) * 0.125) }
        XCTAssertEqual(TabLayout(data: data(notes: notes), instrument: .guitar).barsPerRow, 1)
    }

    func testANoteJustBeforeABarLineBelongsToThatBar() {
        let layout = TabLayout(data: data(notes: [note("early", at: 3.98)]), instrument: .guitar)

        XCTAssertTrue(layout.rows[0].columns.isEmpty)
        XCTAssertEqual(layout.rows[1].columns.map(\.time), [4])
        XCTAssertEqual(layout.rows[1].columns[0].notes[0].startTime, 3.98, "The note keeps its own time")
    }

    func testWhatIsDrawnBeforeTheFirstDownbeatIsAlsoRead() {
        let chord = TabChord(id: "c", startTime: 0, endTime: 2, name: "G", confidence: nil, edited: false)
        let layout = TabLayout(
            data: data(downbeats: [0.25, 2.25, 4.25, 6.25], notes: [note("a", at: 0.22)], chords: [chord]),
            instrument: .guitar)
        let row = layout.rows[0]

        XCTAssertEqual(
            layout.spokenText(for: row.bars[0], in: row, instrument: .guitar, beatsPerBar: 4),
            "Bar 1. Chord G. Beat 1: High E string, open.")
    }

    func testATapOnANoteJumpsToItAndElsewhereToTheBar() {
        let layout = TabLayout(data: data(notes: [note("a", at: 2.5)]), instrument: .guitar)
        let row = layout.rows[0]
        let onNote = layout.x(of: 2.5, in: row)

        XCTAssertEqual(layout.jumpTime(atX: onNote + 0.01, reach: 0.03, in: row), 2.5)
        XCTAssertEqual(layout.jumpTime(atX: 0.9, reach: 0.03, in: row), 2, "The second bar")
        XCTAssertEqual(layout.jumpTime(atX: 0.2, reach: 0.03, in: row), 0, "The first bar")
        XCTAssertEqual(layout.jumpTime(atX: -0.1, reach: 0.03, in: row), 0, "The string labels")
    }

    func testVoiceOverReadsABar() {
        let chord = TabChord(id: "c", startTime: 0, endTime: 2, name: "F#m", confidence: nil, edited: false)
        let notes = [note("a", at: 0, string: 6, fret: 2), note("b", at: 0.75, string: 1, fret: 0)]
        let layout = TabLayout(data: data(notes: notes, chords: [chord]), instrument: .guitar)
        let row = layout.rows[0]

        XCTAssertEqual(
            layout.spokenText(for: row.bars[0], in: row, instrument: .guitar, beatsPerBar: 4),
            "Bar 1. Chord F sharp minor. Beat 1: Low E string, fret 2. Beat 2 and: High E string, open.")
        XCTAssertEqual(
            layout.spokenText(for: row.bars[1], in: row, instrument: .guitar, beatsPerBar: 4), "Bar 2. No notes.")
    }

    /// P8-01: each note of a bar is named in the bar's VoiceOver actions (Edit note), with its beat.
    func testEachNoteOfABarIsNamedForItsEditAction() {
        var unsure = note("b", at: 0.75, string: 1, fret: 0)
        unsure.confidence = 0.2
        let notes = [note("a", at: 0, string: 6, fret: 2), note("c", at: 0, string: 5, fret: 0), unsure]
        let layout = TabLayout(data: data(notes: notes), instrument: .guitar)
        let row = layout.rows[0]

        XCTAssertEqual(
            layout.spokenNotes(in: row.bars[0], of: row, instrument: .guitar, beatsPerBar: 4),
            [
                .init(id: "a", text: "Beat 1: Low E string, fret 2"), .init(id: "c", text: "Beat 1: A string, open"),
                .init(id: "b", text: "Beat 2 and: High E string, open, not sure"),
            ])
        XCTAssertEqual(layout.spokenNotes(in: row.bars[1], of: row, instrument: .guitar, beatsPerBar: 4), [])
    }

    /// P6-02: a note or chord with a "?" says so, in plain words (RC-12).
    func testVoiceOverSaysWhenANoteOrChordIsUnsure() {
        let chord = TabChord(id: "c", startTime: 0, endTime: 2, name: "G", confidence: 0.5, edited: false)
        var unsure = note("a", at: 0, string: 6, fret: 3)
        unsure.confidence = 0.2
        var checked = note("b", at: 0.75, string: 1, fret: 0)
        checked.confidence = 0.2
        checked.edited = true
        let layout = TabLayout(data: data(notes: [unsure, checked], chords: [chord]), instrument: .guitar)
        let row = layout.rows[0]

        XCTAssertEqual(
            layout.spokenText(for: row.bars[0], in: row, instrument: .guitar, beatsPerBar: 4),
            "Bar 1. Chord G, not sure. Beat 1: Low E string, fret 3, not sure. Beat 2 and: High E string, open.")
    }

    func testTheSampleSongMatchesItsAudio() throws {
        let sample = try XCTUnwrap(SampleSong.load())
        let audio = try XCTUnwrap(Bundle.main.url(forResource: "sample-song", withExtension: "m4a"))

        XCTAssertEqual(try LocalAudioStore.fingerprint(ofFileAt: audio), sample.data.audioSha256)
        XCTAssertNotNil(sample.data.guitar)
        XCTAssertNotNil(sample.data.bass)
    }
}
