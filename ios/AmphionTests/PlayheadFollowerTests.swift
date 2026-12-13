import XCTest

@testable import Amphion

/// #184: where the tab is scrolled to while a song plays. The marker scrolled to the top of the screen moves with the
/// song, so the tab moves smoothly, with no jump as the playhead moves on to the next row.
final class PlayheadFollowerTests: XCTestCase {
    private let spacing: CGFloat = 18
    private let ids = ["guitar-0", "guitar-1"]
    private let frames = [
        "guitar-0": CGRect(x: 16, y: 400, width: 350, height: 200),
        "guitar-1": CGRect(x: 16, y: 618, width: 350, height: 200),
    ]

    /// Four bars of two seconds, a note in each: two rows of two bars, 0 to 4 s and 4 to 8 s.
    private var layout: TabLayout {
        let notes = (0..<4).map { bar in
            TabNote(
                id: "n\(bar)", startTime: Double(bar) * 2 + 0.5, duration: 0.4, string: 1, fret: 0, pitch: 64,
                confidence: 0.9, edited: false)
        }
        let data = TabData(
            schemaVersion: 1, audioSha256: String(repeating: "a", count: 64), duration: 8, key: nil, bpm: nil,
            tuningOffsetCents: nil, beatsPerBar: 4, beats: [0, 2, 4, 6], downbeats: [0, 2, 4, 6], chords: [],
            guitar: InstrumentTab(notes: notes), bass: nil)
        return TabLayout(data: data, instrument: .guitar)
    }

    private func y(at time: Double, frames: [String: CGRect]? = nil) -> CGFloat? {
        PlayheadFollower.markerY(
            time: time, layout: layout, rowIDs: ids, frames: frames ?? self.frames, spacing: spacing)
    }

    func testTheRowStartsARowDownAndReachesTheTopAsItEnds() throws {
        XCTAssertEqual(layout.rows.count, 2)
        let margin = PlayheadFollower.margin
        // As the first row starts, it sits one row (200 + 18) and the margin below the top of the screen.
        XCTAssertEqual(try XCTUnwrap(y(at: 0)), 400 - margin - 218, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(y(at: 2)), 400 - margin - 109, accuracy: 0.01)
        // As it ends, it is at the top, with the margin above it.
        XCTAssertEqual(try XCTUnwrap(y(at: 3.999)), 400 - margin, accuracy: 0.2)
    }

    func testNoJumpAsThePlayheadMovesOnToTheNextRow() throws {
        let end = try XCTUnwrap(y(at: 3.999))
        let next = try XCTUnwrap(y(at: 4))
        XCTAssertEqual(end, next, accuracy: 0.2)
        // And it keeps moving the same way across the next row.
        XCTAssertEqual(try XCTUnwrap(y(at: 6)), 618 - PlayheadFollower.margin - 109, accuracy: 0.01)
    }

    func testMovesSteadilyWithTheSong() throws {
        let positions = try stride(from: 0.0, to: 8, by: 0.25).map { try XCTUnwrap(y(at: $0)) }
        let moves = zip(positions, positions.dropFirst()).map { $1 - $0 }
        XCTAssertTrue(moves.allSatisfy { $0 > 0 }, "\(moves)")
        XCTAssertLessThan((moves.max() ?? 0) - (moves.min() ?? 0), 0.5, "The same pace throughout: \(moves)")
    }

    func testALoopStartingOverGoesBackToTheLoopsStart() {
        XCTAssertEqual(y(at: 7.9) ?? 0, 618 - PlayheadFollower.margin - 218 * 0.025, accuracy: 0.01)
        XCTAssertLessThan(y(at: 0) ?? .infinity, y(at: 7.9) ?? 0)
    }

    func testWaitsUntilThePlayheadsRowHasBeenSeen() {
        XCTAssertNil(y(at: 5, frames: ["guitar-0": frames["guitar-0"]!]))
    }

    func testNeverAboveTheTopOfTheTab() {
        let high = ["guitar-0": CGRect(x: 16, y: 100, width: 350, height: 200)]
        XCTAssertEqual(y(at: 0, frames: high), 0)
    }
}
