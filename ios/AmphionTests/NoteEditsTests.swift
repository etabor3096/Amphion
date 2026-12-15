import XCTest

@testable import Amphion

final class NoteEditsTests: XCTestCase {
    private let guitar = NoteEdits(instrument: .guitar)

    /// G3 (pitch 55): open G string, or fret 5 on D, 10 on A, 15 on low E.
    private func note(
        _ id: String, at time: Double = 1, string: Int = 3, fret: Int = 0, pitch: Int = 55, confidence: Double = 0.4
    ) -> TabNote {
        TabNote(
            id: id, startTime: time, duration: 0.5, string: string, fret: fret, pitch: pitch, confidence: confidence,
            edited: false)
    }

    private func data(_ notes: [TabNote], bass: [TabNote]? = nil) -> TabData {
        TabData(
            schemaVersion: 1, audioSha256: String(repeating: "a", count: 64), duration: 8, key: nil, bpm: nil,
            tuningOffsetCents: nil, beatsPerBar: 4, beats: [0, 0.5, 1, 1.5, 2], downbeats: [0, 2], chords: [],
            guitar: InstrumentTab(notes: notes), bass: bass.map(InstrumentTab.init))
    }

    private func only(_ data: TabData) throws -> TabNote { try XCTUnwrap(data.guitar?.notes.first) }

    func testANewFretChangesThePitchAndMarksTheNoteEdited() throws {
        var tab = data([note("n")])

        guitar.setFret(2, of: "n", in: &tab)

        let edited = try only(tab)
        XCTAssertEqual(edited.fret, 2)
        XCTAssertEqual(edited.pitch, 57)
        XCTAssertTrue(edited.edited)
    }

    func testAFretOutsideTheNeckIsRefused() throws {
        var tab = data([note("n")])
        guitar.setFret(-1, of: "n", in: &tab)
        guitar.setFret(Instrument.maxFret + 1, of: "n", in: &tab)
        XCTAssertEqual(tab, data([note("n")]))
    }

    func testMoveOnlyOffersStringsThatCanPlayThePitch() {
        let options = guitar.moveOptions(for: note("n"), among: [note("n")])

        XCTAssertEqual(options.map(\.string), [1, 2, 4, 5, 6])
        XCTAssertEqual(options.first { $0.string == 1 }?.blocked, .tooLow, "the high E string can't go below E4")
        XCTAssertEqual(options.first { $0.string == 2 }?.blocked, .tooLow)
        XCTAssertEqual(options.first { $0.string == 4 }, StringOption(string: 4, fret: 5, blocked: nil))
        XCTAssertEqual(options.first { $0.string == 5 }, StringOption(string: 5, fret: 10, blocked: nil))
        XCTAssertEqual(options.first { $0.string == 6 }, StringOption(string: 6, fret: 15, blocked: nil))
    }

    func testAStringAboveTheTopFretIsTooHigh() {
        // E5 (76) on the low E string would be fret 36.
        let high = note("n", string: 1, fret: 12, pitch: 76)
        let options = guitar.moveOptions(for: high, among: [high])
        XCTAssertEqual(options.first { $0.string == 6 }?.blocked, .tooHigh)
        XCTAssertEqual(options.first { $0.string == 2 }, StringOption(string: 2, fret: 17, blocked: nil))
    }

    func testAStringThatIsAlreadySoundingIsBusy() {
        let busy = note("other", at: 1.2, string: 4, fret: 2, pitch: 52)
        let options = guitar.moveOptions(for: note("n"), among: [note("n"), busy])
        XCTAssertEqual(options.first { $0.string == 4 }?.blocked, .busy)
    }

    func testMovingKeepsThePitchAndChangesTheFret() throws {
        var tab = data([note("n")])

        guitar.move("n", toString: 4, in: &tab)

        let moved = try only(tab)
        XCTAssertEqual(moved.string, 4)
        XCTAssertEqual(moved.fret, 5)
        XCTAssertEqual(moved.pitch, 55)
        XCTAssertTrue(moved.edited)
    }

    func testAMoveToAStringThatCanNotPlayItIsRefused() {
        var tab = data([note("n")])
        guitar.move("n", toString: 1, in: &tab)
        XCTAssertEqual(tab, data([note("n")]))
    }

    func testDeletingRemovesOnlyThatNote() {
        var tab = data([note("a"), note("b", at: 2)])
        guitar.delete("a", in: &tab)
        XCTAssertEqual(tab.guitar?.notes.map(\.id), ["b"])
    }

    func testAnAddedNoteIsAnOpenStringNoteInTimeOrderAndEdited() throws {
        var tab = data([note("a", at: 0.5), note("b", at: 2)])

        let id = try XCTUnwrap(guitar.add(string: 5, at: 1, length: 0.5, in: &tab))

        let notes = try XCTUnwrap(tab.guitar?.notes)
        XCTAssertEqual(notes.map(\.id), ["a", id, "b"])
        let added = notes[1]
        XCTAssertEqual(added.string, 5)
        XCTAssertEqual(added.fret, 0)
        XCTAssertEqual(added.pitch, 45)
        XCTAssertTrue(added.edited)
        XCTAssertFalse(added.isUnsure)
    }

    func testAnAddedNoteStopsBeforeTheNextNoteOnItsString() throws {
        var tab = data([note("next", at: 1.2, string: 5, fret: 0, pitch: 45)])
        let id = try XCTUnwrap(guitar.add(string: 5, at: 1, length: 1, in: &tab))
        let added = try XCTUnwrap(tab.guitar?.notes.first { $0.id == id })
        XCTAssertLessThan(added.startTime + added.duration, 1.2)
    }

    func testNoNoteIsAddedWhereTheStringIsAlreadySounding() {
        var tab = data([note("a", at: 1)])
        XCTAssertNil(guitar.add(string: 3, at: 1.1, length: 0.5, in: &tab))
        XCTAssertEqual(tab.guitar?.notes.count, 1)
    }

    func testEditedAndConfirmedNotesShowNoQuestionMark() throws {
        var tab = data([note("a", confidence: 0.3), note("b", at: 2, confidence: 0.3)])
        XCTAssertTrue(try only(tab).isUnsure)

        guitar.setFret(1, of: "a", in: &tab)
        guitar.confirm("b", in: &tab)

        XCTAssertEqual(tab.guitar?.notes.map(\.isUnsure), [false, false])
    }

    func testASureNoteNeverShowsAQuestionMark() {
        XCTAssertFalse(note("n", confidence: 0.9).isUnsure)
    }

    func testBassEditsChangeOnlyTheBass() throws {
        let bassNote = TabNote(
            id: "b", startTime: 1, duration: 1, string: 4, fret: 3, pitch: 31, confidence: 0.9, edited: false)
        var tab = data([note("g")], bass: [bassNote])

        NoteEdits(instrument: .bass).setFret(5, of: "b", in: &tab)

        XCTAssertEqual(tab.bass?.notes.first?.pitch, 33)
        XCTAssertEqual(tab.guitar, data([note("g")]).guitar)
    }

    func testPitchNames() {
        XCTAssertEqual(NoteEditorSheet.pitchName(55), "G3")
        XCTAssertEqual(NoteEditorSheet.pitchName(61), "C♯4")
    }
}
