import Foundation

extension TabChord {
    /// Would show a "?" marker. The recognizer gives no score today (`confidence` is `nil`), so no chord is flagged until
    /// P6-01 (OQ-01) decides how; a chord the user picked never is (RC-20).
    var isUnsure: Bool { !edited && (confidence.map { $0 < TabNote.lowConfidence } ?? false) }
}

/// The chord names the user can pick (US-11). Only names the tab format allows: a note name, with "m" for minor
/// (`pipeline/rc20.schema.json`, `^[A-G][#b]?m?$`). Sharps, as the analysis writes them.
enum ChordNames {
    static let roots = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    static let major = roots
    static let minor = roots.map { $0 + "m" }
    static let all = major + minor

    static func isAllowed(_ name: String) -> Bool {
        name.range(of: "^[A-G][#b]?m?$", options: .regularExpression) != nil
    }
}

/// Changes the user makes to the chord line (US-11). Chords belong to the song, not to one instrument.
enum ChordEdits {
    /// Gives the chord a new name and marks it user-edited, so it loses its "?". Picking the same name confirms it.
    static func rename(_ id: String, to name: String, in data: inout TabData) {
        guard ChordNames.isAllowed(name), let index = data.chords.firstIndex(where: { $0.id == id }) else { return }
        data.chords[index].name = name
        data.chords[index].edited = true
    }
}
