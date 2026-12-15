import FirebaseFirestore
import XCTest

@testable import Amphion

/// Saving edits (P6-05): each edit is written to the stored chunk that holds it, and only that one, and Undo takes edits
/// back newest first (US-11).
@MainActor
final class TabChunkingTests: XCTestCase {
    private let chunking = TabChunking(starts: [0, 10, 20])

    private func note(_ id: String, at time: Double, string: Int = 3, fret: Int = 0, pitch: Int = 55) -> TabNote {
        TabNote(
            id: id, startTime: time, duration: 0.4, string: string, fret: fret, pitch: pitch, confidence: 0.9,
            edited: false)
    }

    private func chord(_ id: String, at time: Double, _ name: String) -> TabChord {
        TabChord(id: id, startTime: time, endTime: time + 2, name: name, confidence: nil, edited: false)
    }

    /// Two notes at once in every chunk, so a change that reorders notes would show in every chunk.
    private func tab() -> TabData {
        let notes = [1.0, 11, 21].flatMap { time in
            [note("low-\(Int(time))", at: time, string: 4, fret: 2, pitch: 52), note("high-\(Int(time))", at: time)]
        }
        return TabData(
            schemaVersion: 1, audioSha256: String(repeating: "a", count: 64), duration: 30, key: nil, bpm: nil,
            tuningOffsetCents: nil, beatsPerBar: 4, beats: [0, 1, 2], downbeats: [0], chords:
                [chord("c0", at: 0, "G"), chord("c1", at: 10, "Em"), chord("c2", at: 20, "C")],
            guitar: InstrumentTab(notes: notes), bass: InstrumentTab(notes: [note("b", at: 12, string: 2, pitch: 38)]))
    }

    func testAnItemIsInTheChunkWhereItStartsAsTheServiceStoresIt() {
        XCTAssertEqual(chunking.index(of: 0), 0)
        XCTAssertEqual(chunking.index(of: 9.999), 0)
        XCTAssertEqual(chunking.index(of: 10), 1, "an item on a chunk's first beat is in that chunk")
        XCTAssertEqual(chunking.index(of: 29), 2)
        XCTAssertEqual(chunking.index(of: -1), 0)
        XCTAssertEqual(TabChunking(starts: []).starts, [0])
    }

    func testAFretChangeRewritesOnlyItsChunk() throws {
        let old = tab()
        var new = old
        NoteEdits(instrument: .guitar).setFret(5, of: "high-11", in: &new)

        let edits = chunking.edits(from: old, to: new)

        XCTAssertEqual(edits.map(\.documentID), ["guitar_1"])
        guard case .notes(let notes) = try XCTUnwrap(edits.first).content else { return XCTFail("not notes") }
        XCTAssertEqual(notes.map(\.id), ["low-11", "high-11"], "the whole chunk, in its order")
        XCTAssertEqual(notes[1].fret, 5)
        XCTAssertEqual(chunking.applying(edits, to: old), new)
    }

    func testAnAddedNoteChangesOnlyTheChunkItStartsIn() throws {
        let old = tab()
        var new = old
        let id = try XCTUnwrap(NoteEdits(instrument: .guitar).add(string: 1, at: 21, length: 1, in: &new))

        let edits = chunking.edits(from: old, to: new)

        XCTAssertEqual(edits.map(\.documentID), ["guitar_2"])
        XCTAssertEqual(new.guitar?.notes.filter { $0.startTime == 21 }.map(\.id), ["low-21", "high-21", id])
        XCTAssertEqual(chunking.applying(edits, to: old), new)
    }

    func testDeletingABassNoteAndRenamingAChordChangeOnlyTheirChunks() {
        let old = tab()
        var new = old
        NoteEdits(instrument: .bass).delete("b", in: &new)
        ChordEdits.rename("c2", to: "Am", in: &new)

        let edits = chunking.edits(from: old, to: new)

        XCTAssertEqual(edits.map(\.documentID), ["bass_1", "chords_2"])
        XCTAssertEqual(edits.first?.content, .notes([]))
        XCTAssertEqual(chunking.applying(edits, to: old), new)
    }

    func testNoChangeWritesNothing() {
        XCTAssertTrue(chunking.edits(from: tab(), to: tab()).isEmpty)
    }

    func testTheStoredChunksGiveWhereEachStarts() throws {
        let stored = try TabChunkTests.stored()
        let decoder = Firestore.Decoder()
        let result = try decoder.decode(SongResult.self, from: stored.song)
        let chunks = try stored.tabs.values.map { try decoder.decode(TabChunk.self, from: $0) }

        let tab = try StoredTab(
            result: result, chunks: chunks, audioSha256: try XCTUnwrap(stored.song["audioSha256"] as? String))

        XCTAssertEqual(tab.chunking.starts, [0])
        XCTAssertEqual(tab.data, try TabChunkTests.sample())
    }

    /// Notes and chords are written in exactly the stored form, with every field and null for a missing value.
    func testSavedNotesAndChordsAreInTheStoredForm() throws {
        let stored = try TabChunkTests.stored()
        let sample = try TabChunkTests.sample()

        let notes = FirebaseSongCloud.fields(.notes(sample.guitar?.notes ?? []))["notes"] as? NSArray
        let chords = FirebaseSongCloud.fields(.chords(sample.chords))["chords"] as? NSArray

        XCTAssertEqual(notes, stored.tabs["guitar_0"]?["notes"] as? NSArray)
        XCTAssertEqual(chords, stored.tabs["chords_0"]?["chords"] as? NSArray)
        let first = try XCTUnwrap(chords?.firstObject as? [String: Any])
        XCTAssertTrue(first["confidence"] is NSNull, "a chord with no score keeps its null")
    }

    func testTheEditorSavesEachEditAndUndoesThemNewestFirst() {
        var written: [[ChunkEdit]] = []
        let editor = TabEditor(StoredTab(data: tab(), chunking: chunking)) { edits, _ in written.append(edits) }
        let original = editor.data
        XCTAssertFalse(editor.canUndo)

        var first = original
        NoteEdits(instrument: .guitar).setFret(7, of: "low-1", in: &first)
        editor.change(to: first)
        var second = first
        ChordEdits.rename("c1", to: "E", in: &second)
        editor.change(to: second)
        editor.change(to: second)

        XCTAssertEqual(written.map { $0.map(\.documentID) }, [["guitar_0"], ["chords_1"]], "no write for no change")

        editor.undo()
        XCTAssertEqual(editor.data, first)
        editor.undo()
        XCTAssertEqual(editor.data, original)
        XCTAssertFalse(editor.canUndo)
        editor.undo()

        XCTAssertEqual(
            written.map { $0.map(\.documentID) }, [["guitar_0"], ["chords_1"], ["chords_1"], ["guitar_0"]],
            "each undo writes its chunk back")
        XCTAssertEqual(written[3].first?.content, chunking.edits(from: first, to: original).first?.content)
    }

    /// The sample's tab stored as the processing service would store it with these chunk starts
    /// (`pipeline/function/results.py`, `split`).
    nonisolated static func stored(_ data: TabData, starts: [Double]) -> TabChunkTests.Stored {
        let chunking = TabChunking(starts: starts)
        let ends = Array(starts.dropFirst()) + [data.duration]
        var tabs: [String: [String: Any]] = [:]
        for index in starts.indices {
            let base: [String: Any] = [
                "schemaVersion": 1, "index": index, "startTime": starts[index], "endTime": ends[index],
                "firstBar": NSNull(),
            ]
            func inChunk(_ time: Double) -> Bool { chunking.index(of: time) == index }
            for (part, notes) in [("guitar", data.guitar?.notes), ("bass", data.bass?.notes)] {
                guard let notes else { continue }
                tabs["\(part)_\(index)"] = base.merging(
                    FirebaseSongCloud.fields(.notes(notes.filter { inChunk($0.startTime) }))
                ) { $1 }.merging(["part": part]) { $1 }
            }
            tabs["chords_\(index)"] = base.merging(
                FirebaseSongCloud.fields(.chords(data.chords.filter { inChunk($0.startTime) }))
            ) { $1 }.merging([
                "part": "chords", "beats": data.beats.filter(inChunk), "downbeats": data.downbeats.filter(inChunk),
            ]) { $1 }
        }
        var parts: [String] = []
        if data.guitar != nil { parts.append("guitar") }
        if data.bass != nil { parts.append("bass") }
        let song: [String: Any] = [
            "title": "Sample riff", "duration": data.duration, "audioSha256": data.audioSha256, "status": "ready",
            "schemaVersion": 1, "key": data.key ?? NSNull(), "bpm": data.bpm ?? NSNull(),
            "tuningOffsetCents": data.tuningOffsetCents ?? NSNull(), "beatsPerBar": data.beatsPerBar ?? NSNull(),
            "chunkCount": starts.count, "parts": parts,
        ]
        return TabChunkTests.Stored(song: song, tabs: tabs)
    }
}
