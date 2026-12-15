import Foundation

/// One bar of the tab, in song time.
struct TabBar: Equatable, Sendable {
    /// The bar number shown above it. `nil` for stretches the analysis found no bar lines in.
    let number: Int?
    let start: Double
    let end: Double
}

/// Notes that start together, drawn stacked in one column.
struct TabColumn: Equatable, Sendable {
    let time: Double
    var notes: [TabNote]
}

/// One line of the tab: a few bars side by side. Column and chord times are where they are drawn.
struct TabRow: Equatable, Identifiable, Sendable {
    let id: Int
    let bars: [TabBar]
    var columns: [TabColumn]
    var chords: [TabChord]

    var start: Double { bars[0].start }
    var end: Double { bars[bars.count - 1].end }
}

/// Where everything goes on the tab. Notes, chords, taps and the playhead all use the same mapping between song time and
/// horizontal position, so the playhead reaches a note exactly when it sounds.
struct TabLayout: Equatable, Sendable {
    /// The share of each bar kept clear next to its bar lines, so fret numbers never sit on them.
    static let barInset = 0.07
    /// Notes starting this close together are one column: a strum is never perfectly simultaneous.
    static let columnTolerance = 0.05
    /// A chord change heard this close to a beat is drawn on that beat.
    static let chordTolerance = 0.2
    /// A bar with more columns than this gets a row to itself.
    static let busyBarColumns = 8

    let barsPerRow: Int
    let rows: [TabRow]

    init(data: TabData, instrument: Instrument) {
        let notes = (instrument.tab(in: data)?.notes ?? [])
            .filter { note in
                guard let string = note.string, note.fret != nil else { return false }
                return instrument.stringLabels.indices.contains(string - 1)
            }
            .sorted { ($0.startTime, $0.pitch) < ($1.startTime, $1.pitch) }
        let bars = Self.bars(of: data, firstNote: notes.first?.startTime)
        // Where each thing is drawn and read. The analysis hears a note or chord change a little early or late, and one
        // heard a few hundredths of a second before a bar line belongs to the bar it starts, not the one before. Only
        // the drawing moves: the notes keep their own times for playback.
        let songStart = bars[0].start
        let lastMoment = bars[bars.count - 1].end - 0.001
        let barStarts = bars.map(\.start)
        let beats = (data.beats + data.downbeats).sorted()
        func shown(_ time: Double, snappingTo marks: [Double], within tolerance: Double) -> Double {
            let nearest = marks.min { abs($0 - time) < abs($1 - time) }
            let snapped = nearest.flatMap { abs($0 - time) <= tolerance ? $0 : nil } ?? time
            return min(max(snapped, songStart), lastMoment)
        }
        let columns = Self.columns(of: notes).map { column in
            // A note only moves forward, onto a bar line it just missed.
            let line = barStarts.first { $0 > column.time && $0 - column.time <= Self.columnTolerance }
            return TabColumn(time: min(max(line ?? column.time, songStart), lastMoment), notes: column.notes)
        }

        let busy = bars.map { bar in columns.count { $0.time >= bar.start && $0.time < bar.end } }.sorted()
        // The ninth tenth, so one crowded bar doesn't change the whole song.
        let typical = busy.isEmpty ? 0 : busy[(busy.count - 1) * 9 / 10]
        let barsPerRow = typical > Self.busyBarColumns ? 1 : 2
        self.barsPerRow = barsPerRow

        var rows = stride(from: 0, to: bars.count, by: barsPerRow).enumerated().map { index, first in
            TabRow(id: index, bars: Array(bars[first..<min(first + barsPerRow, bars.count)]), columns: [], chords: [])
        }
        for column in columns {
            rows[Self.index(at: column.time, in: rows)].columns.append(column)
        }
        for var chord in data.chords {
            chord.startTime = shown(chord.startTime, snappingTo: beats, within: Self.chordTolerance)
            rows[Self.index(at: chord.startTime, in: rows)].chords.append(chord)
        }
        self.rows = rows
    }

    /// False when there is nothing to draw: no part was found, or none of its notes fits on a string.
    var hasNotes: Bool {
        rows.contains { !$0.columns.isEmpty }
    }

    /// The row that holds a song time. Times before the first row or after the last belong to those rows.
    func rowIndex(at time: Double) -> Int {
        Self.index(at: time, in: rows)
    }

    /// The bar that holds a song time.
    func bar(at time: Double) -> TabBar {
        let bars = rows[rowIndex(at: time)].bars
        return bars.first { time < $0.end } ?? bars[bars.count - 1]
    }

    /// Where a song time falls across its row: 0 is the row's left edge, 1 its right.
    func x(of time: Double, in row: TabRow) -> Double {
        let offset = row.bars.firstIndex { time < $0.end } ?? row.bars.count - 1
        let bar = row.bars[offset]
        let progress = min(max((time - bar.start) / (bar.end - bar.start), 0), 1)
        return (Double(offset) + Self.barInset + progress * (1 - 2 * Self.barInset)) / Double(barsPerRow)
    }

    /// The song time at a position across a row; the reverse of `x(of:in:)`.
    func time(atX x: Double, in row: TabRow) -> Double {
        let scaled = min(max(x, 0), 1) * Double(barsPerRow)
        let offset = min(Int(scaled), row.bars.count - 1)
        let bar = row.bars[offset]
        let progress = min(max((scaled - Double(offset) - Self.barInset) / (1 - 2 * Self.barInset), 0), 1)
        return bar.start + progress * (bar.end - bar.start)
    }

    private static func index(at time: Double, in rows: [TabRow]) -> Int {
        var low = 0
        var high = rows.count - 1
        while low < high {
            let middle = (low + high) / 2
            if time < rows[middle].end { high = middle } else { low = middle + 1 }
        }
        return low
    }

    /// Bars come from the downbeats. Whatever the analysis left out, before the first one or long after the last, is cut
    /// into unnumbered stretches of about a bar, so no note is dropped and no row is overfull.
    private static func bars(of data: TabData, firstNote: Double?) -> [TabBar] {
        let duration = max(data.duration, 0.1)
        let downbeats = data.downbeats.filter { $0 >= 0 && $0 < duration }.sorted()
        let lengths = zip(downbeats.dropFirst(), downbeats).map { $0 - $1 }.filter { $0 > 0.2 }.sorted()
        let typical = lengths.isEmpty ? 2.0 : lengths[lengths.count / 2]

        func unnumbered(from start: Double, to end: Double) -> [TabBar] {
            let count = max(Int(((end - start) / typical).rounded()), 1)
            let length = (end - start) / Double(count)
            return (0..<count).map {
                TabBar(number: nil, start: start + Double($0) * length, end: start + Double($0 + 1) * length)
            }
        }

        guard let first = downbeats.first, let last = downbeats.last else {
            return unnumbered(from: 0, to: duration)
        }
        var bars: [TabBar] = []
        if let firstNote, firstNote < first - columnTolerance {
            bars += unnumbered(from: 0, to: first)
        }
        for (index, start) in downbeats.enumerated().dropLast() where downbeats[index + 1] > start {
            bars.append(TabBar(number: index + 1, start: start, end: downbeats[index + 1]))
        }
        let end = min(last + typical, duration)
        if duration - end > typical / 2 {
            bars.append(TabBar(number: downbeats.count, start: last, end: end))
            bars += unnumbered(from: end, to: duration)
        } else {
            bars.append(TabBar(number: downbeats.count, start: last, end: duration))
        }
        return bars
    }

    private static func columns(of notes: [TabNote]) -> [TabColumn] {
        var columns: [TabColumn] = []
        for note in notes {
            if let last = columns.last, note.startTime - last.time <= columnTolerance,
                !last.notes.contains(where: { $0.string == note.string })
            {
                columns[columns.count - 1].notes.append(note)
            } else {
                columns.append(TabColumn(time: note.startTime, notes: [note]))
            }
        }
        return columns
    }

    /// Where a tap should take the song: to the note tapped, or else to the start of the bar tapped. `x` is the position
    /// across the row, and `reach` how far from a note still counts as tapping it, both in the same units as `x(of:in:)`.
    func jumpTime(atX x: Double, reach: Double, in row: TabRow) -> Double {
        let nearest = row.columns.min { abs(self.x(of: $0.time, in: row) - x) < abs(self.x(of: $1.time, in: row) - x) }
        if let nearest, abs(self.x(of: nearest.time, in: row) - x) <= reach {
            return nearest.notes.map(\.startTime).min() ?? nearest.time
        }
        let offset = min(max(Int(x * Double(barsPerRow)), 0), row.bars.count - 1)
        return row.bars[offset].start
    }

    /// What VoiceOver reads for one bar (RC-12), for example "Bar 3. Chord G. Beat 1: A string, fret 2." A note or
    /// chord with a "?" marker adds "not sure" (US-10), for example "Chord G, not sure".
    func spokenText(for bar: TabBar, in row: TabRow, instrument: Instrument, beatsPerBar: Int?) -> String {
        var parts = [bar.number.map { String(localized: "Bar \($0)") } ?? String(localized: "Between bars")]
        let chords = row.chords.filter { $0.startTime >= bar.start && $0.startTime < bar.end }
        parts += chords.map {
            String(localized: "Chord \(Self.spoken(chord: $0.name))") + ($0.isUnsure ? Self.unsure : "")
        }
        let columns = row.columns.filter { $0.time >= bar.start && $0.time < bar.end }
        for column in columns {
            let notes = column.notes
                .sorted { ($0.string ?? 0) > ($1.string ?? 0) }
                .compactMap { Self.spoken(note: $0, instrument: instrument) }
                .joined(separator: String(localized: " and "))
            parts.append(Self.onBeat(notes, at: column.time, in: bar, beatsPerBar: beatsPerBar))
        }
        if columns.isEmpty { parts.append(String(localized: "No notes")) }
        return parts.joined(separator: ". ") + "."
    }

    /// One note of a bar as VoiceOver names it in the bar's actions, for example "Beat 2: G string, open".
    struct SpokenNote: Identifiable, Equatable {
        let id: String
        let text: String
    }

    /// The bar's notes, in the order VoiceOver reads them, each with its beat.
    func spokenNotes(in bar: TabBar, of row: TabRow, instrument: Instrument, beatsPerBar: Int?) -> [SpokenNote] {
        row.columns.filter { $0.time >= bar.start && $0.time < bar.end }.flatMap { column in
            column.notes
                .sorted { ($0.string ?? 0) > ($1.string ?? 0) }
                .compactMap { note -> SpokenNote? in
                    guard let text = Self.spoken(note: note, instrument: instrument) else { return nil }
                    return SpokenNote(
                        id: note.id, text: Self.onBeat(text, at: column.time, in: bar, beatsPerBar: beatsPerBar))
                }
        }
    }

    /// "A string, fret 2", or "A string, open", with ", not sure" when it has a "?" marker.
    private static func spoken(note: TabNote, instrument: Instrument) -> String? {
        guard let string = note.string, let fret = note.fret else { return nil }
        let position = fret == 0 ? String(localized: "open") : String(localized: "fret \(fret)")
        let name = instrument.stringNames[string - 1]
        return String(localized: "\(name) string, \(position)") + (note.isUnsure ? unsure : "")
    }

    /// Puts the beat before what is played on it: "Beat 1: …", or "Beat 1 and: …" for an eighth note after it.
    private static func onBeat(_ notes: String, at time: Double, in bar: TabBar, beatsPerBar: Int?) -> String {
        guard let beatsPerBar, bar.number != nil else { return notes }
        let beats = (time - bar.start) / (bar.end - bar.start) * Double(beatsPerBar)
        // Rounded to the nearest eighth note, as a player would count it.
        let halves = min(Int((beats * 2).rounded()), beatsPerBar * 2 - 1)
        let beat = halves / 2 + 1
        return halves % 2 == 1
            ? String(localized: "Beat \(beat) and: \(notes)") : String(localized: "Beat \(beat): \(notes)")
    }

    /// Added to a note or chord VoiceOver reads when it has a "?" marker.
    static var unsure: String { String(localized: ", not sure") }

    /// A chord name as VoiceOver should say it, for example "C sharp minor".
    static func spoken(chord name: String) -> String {
        var spoken = name.hasSuffix("m") ? String(name.dropLast()) + String(localized: " minor") : name
        spoken = spoken.replacingOccurrences(of: "#", with: String(localized: " sharp"))
        if spoken.dropFirst().first == "b" {
            spoken = String(spoken.prefix(1)) + String(localized: " flat") + spoken.dropFirst(2)
        }
        return spoken
    }
}
