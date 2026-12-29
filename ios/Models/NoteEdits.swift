import Foundation

extension Instrument {
    /// The open strings' MIDI pitches in standard tuning, from string 1 (highest) down.
    var openPitches: [Int] {
        switch self {
        case .guitar: [64, 59, 55, 50, 45, 40]
        case .bass: [43, 38, 33, 28]
        }
    }

    /// The highest fret offered, the same as the pipeline's (`pipeline/amphion_pipeline/tab_weights.py`).
    static let maxFret = 20

    func pitch(string: Int, fret: Int) -> Int { openPitches[string - 1] + fret }
}

/// Below these, a note or chord the user hasn't checked gets a "?" marker (US-10, OQ-01). Chosen from the benchmark in
/// P6-01 (`docs/decisions/OQ-01-confidence-thresholds.md`). The same values as `pipeline/confidence.json`, which the
/// service uses for the song's `flaggedCount`; `pipeline/tests/test_confidence_config.py` and `ConfidenceThresholdsTests`
/// fail if they differ.
enum LowConfidence {
    static let note = 0.55
    static let chord = 0.75
}

extension TabNote {
    /// Shows the "?" marker. A note the user edited or confirmed never does (RC-20).
    var isUnsure: Bool { !edited && confidence < LowConfidence.note }
}

extension TabData {
    /// How many notes (guitar and bass) and chords show a "?": the song's `flaggedCount`, counted the way the service
    /// counts it (`pipeline/function/results.py`, `flagged_count`). The Library card shows it as "N notes to check" (US-10).
    var flaggedCount: Int {
        let notes = (guitar?.notes ?? []) + (bass?.notes ?? [])
        return notes.count(where: \.isUnsure) + chords.count(where: \.isUnsure)
    }
}

/// Where a note could move to keep its pitch, or why it can't.
struct StringOption: Equatable, Identifiable {
    enum Blocked: Equatable {
        case tooLow, tooHigh, busy

        var reason: String {
            switch self {
            case .tooLow: String(localized: "Too low for this string")
            case .tooHigh: String(localized: "Too high for this string")
            case .busy: String(localized: "Another note is playing on it")
            }
        }
    }

    let string: Int
    let fret: Int
    let blocked: Blocked?

    var id: Int { string }
}

/// Changes the user makes to one instrument's notes (US-11). Each marks the note user-edited (RC-20).
struct NoteEdits {
    let instrument: Instrument

    /// True if another note on this string sounds during `start..<end`: one note per string at a time (US-08).
    static func isStringBusy(
        _ notes: [TabNote], string: Int, from start: Double, to end: Double, ignoring id: String? = nil
    ) -> Bool {
        notes.contains { note in
            note.id != id && note.string == string && note.startTime < end && start < note.startTime + note.duration
        }
    }

    /// Every other string, with the fret that plays the same pitch there, or why it can't.
    func moveOptions(for note: TabNote, among notes: [TabNote]) -> [StringOption] {
        instrument.openPitches.indices.map { $0 + 1 }
            .filter { $0 != note.string }
            .map { string in
                let fret = note.pitch - instrument.openPitches[string - 1]
                let blocked: StringOption.Blocked? =
                    if fret < 0 { .tooLow }
                    else if fret > Instrument.maxFret { .tooHigh }
                    else if Self.isStringBusy(
                        notes, string: string, from: note.startTime, to: note.startTime + note.duration,
                        ignoring: note.id) { .busy }
                    else { nil }
                return StringOption(string: string, fret: fret, blocked: blocked)
            }
    }

    /// A new fret on the same string; the pitch follows.
    func setFret(_ fret: Int, of id: String, in data: inout TabData) {
        guard (0...Instrument.maxFret).contains(fret) else { return }
        update(id, in: &data) { note in
            guard let string = note.string else { return }
            note.fret = fret
            note.pitch = instrument.pitch(string: string, fret: fret)
        }
    }

    /// The same pitch on another string. Refused when that string can't play it or is already sounding.
    func move(_ id: String, toString string: Int, in data: inout TabData) {
        let notes = instrument.tab(in: data)?.notes ?? []
        guard let note = notes.first(where: { $0.id == id }),
            let option = moveOptions(for: note, among: notes).first(where: { $0.string == string }),
            option.blocked == nil
        else { return }
        update(id, in: &data) { note in
            note.string = option.string
            note.fret = option.fret
        }
    }

    /// The user listened and the note is right: it stays, without its "?".
    func confirm(_ id: String, in data: inout TabData) {
        update(id, in: &data) { _ in }
    }

    func delete(_ id: String, in data: inout TabData) {
        modifyNotes(in: &data) { $0.removeAll { $0.id == id } }
    }

    /// Adds an open-string note at `time`, lasting `length` or until the next note on that string. Returns its ID, or
    /// `nil` when the string is already sounding there.
    @discardableResult
    func add(string: Int, at time: Double, length: Double, in data: inout TabData) -> String? {
        guard instrument.openPitches.indices.contains(string - 1), length > 0 else { return nil }
        let notes = instrument.tab(in: data)?.notes ?? []
        let nextOnString = notes.filter { $0.string == string && $0.startTime > time }.map(\.startTime).min()
        let duration = min(length, (nextOnString ?? .infinity) - time) * 0.9
        guard duration > 0, !Self.isStringBusy(notes, string: string, from: time, to: time + duration) else {
            return nil
        }
        let prefix = instrument == .guitar ? "g" : "b"
        let id = "\(prefix)-added-\(UUID().uuidString.prefix(8).lowercased())"
        let note = TabNote(
            id: id, startTime: time, duration: duration, string: string, fret: 0,
            pitch: instrument.pitch(string: string, fret: 0), confidence: 1, edited: true)
        // In time order, then pitch, as the tab format keeps notes. The other notes keep their order, so only the
        // stored chunk that gets the note changes (P6-05).
        modifyNotes(in: &data) { notes in
            let index = notes.firstIndex { ($0.startTime, $0.pitch) > (note.startTime, note.pitch) } ?? notes.count
            notes.insert(note, at: index)
        }
        return id
    }

    private func update(_ id: String, in data: inout TabData, change: (inout TabNote) -> Void) {
        modifyNotes(in: &data) { notes in
            guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
            change(&notes[index])
            notes[index].edited = true
        }
    }

    private func modifyNotes(in data: inout TabData, change: (inout [TabNote]) -> Void) {
        switch instrument {
        case .guitar:
            guard var tab = data.guitar else { return }
            change(&tab.notes)
            data.guitar = tab
        case .bass:
            guard var tab = data.bass else { return }
            change(&tab.notes)
            data.bass = tab
        }
    }
}
