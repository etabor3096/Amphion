import XCTest

@testable import Amphion

/// US-08's chord diagrams (P5-10): every chord name the app can show has a diagram and a text alternative (RC-12).
final class ChordShapesTests: XCTestCase {
    func testEveryChordTheAppNamesHasAGuitarAndABassDiagram() {
        for name in ChordNames.all {
            XCTAssertNotNil(ChordShapes.diagram(for: name, instrument: .guitar), name)
            XCTAssertNotNil(ChordShapes.diagram(for: name, instrument: .bass), name)
        }
    }

    func testEveryGuitarShapePlaysOnlyTheChordsNotesWithTheRootLowest() {
        let open = [4, 9, 2, 7, 11, 4]  // E A D G B e, low to high
        for name in ChordNames.all {
            let chord = try! XCTUnwrap(ChordShapes.parse(name))
            let triad: Set = [chord.pitchClass, (chord.pitchClass + (chord.minor ? 3 : 4)) % 12, (chord.pitchClass + 7) % 12]
            let frets = try! XCTUnwrap(ChordShapes.guitar[name], name)
            XCTAssertEqual(frets.count, 6, name)
            let played = frets.enumerated().compactMap { string, fret in fret.map { (open[string] + $0) % 12 } }
            XCTAssertTrue(Set(played).isSubset(of: triad), "\(name) plays \(played)")
            XCTAssertEqual(played.first, chord.pitchClass, "\(name)'s lowest note is its root")
            XCTAssertEqual(Set(played), triad, "\(name) plays all three notes")
        }
    }

    func testTheTextAlternativeSaysOpenPositionOrWhereTheBarreIs() {
        XCTAssertEqual(ChordShapes.diagram(for: "G", instrument: .guitar)?.description, "G major, open position")
        XCTAssertEqual(ChordShapes.diagram(for: "Em", instrument: .guitar)?.description, "E minor, open position")
        XCTAssertEqual(ChordShapes.diagram(for: "F", instrument: .guitar)?.description, "F major, barre chord at fret 1")
        XCTAssertEqual(
            ChordShapes.diagram(for: "C#m", instrument: .guitar)?.description, "C sharp minor, barre chord at fret 4")
    }

    /// P8-01: the shape is also written out, a string at a time, so it doesn't rely on the drawing (RC-12).
    func testAGuitarShapeIsWrittenOutStringByString() {
        XCTAssertEqual(
            ChordShapes.diagram(for: "C", instrument: .guitar)?.fingering,
            [
                "Low E string: don't play", "A string: fret 3", "D string: fret 2", "G string: open",
                "B string: fret 1", "High E string: open",
            ])
        XCTAssertEqual(ChordShapes.diagram(for: "C", instrument: .bass)?.fingering, [])
    }

    func testAShapeHigherThanFiveFretsStartsTheDiagramAtItsBarre() {
        let diagram = ChordShapes.diagram(for: "D#", instrument: .guitar)
        XCTAssertEqual(diagram?.firstFret, 6)
        XCTAssertEqual(ChordShapes.diagram(for: "G", instrument: .guitar)?.firstFret, 1)
        XCTAssertEqual(ChordShapes.diagram(for: "F", instrument: .guitar)?.firstFret, 1)
    }

    func testFlatsFindTheirSharpShape() {
        XCTAssertEqual(ChordShapes.sharpName("Bb"), "A#")
        XCTAssertEqual(ChordShapes.sharpName("Ebm"), "D#m")
        XCTAssertEqual(ChordShapes.spokenName("Bb"), "B flat major")
        XCTAssertEqual(ChordShapes.diagram(for: "Bb", instrument: .guitar)?.frets, ChordShapes.guitar["A#"])
        XCTAssertNil(ChordShapes.diagram(for: "Cmaj7", instrument: .guitar), "not a name the app shows")
    }

    func testBassShowsWhereTheRootIsInTheFirstFiveFrets() {
        let c = ChordShapes.diagram(for: "C", instrument: .bass)
        // E A D G: C is at fret 3 on A and fret 5 on G; on E and D it is past fret 5.
        XCTAssertEqual(c?.frets, [nil, 3, nil, 5])
        XCTAssertEqual(c?.description, "C major, bass note C: A string fret 3, or G string fret 5")
        XCTAssertEqual(
            ChordShapes.diagram(for: "Em", instrument: .bass)?.description,
            "E minor, bass note E: E string open, or D string fret 2")
    }
}
