import Observation
import SwiftUI

/// The Song screen's state: which instrument's tab is shown, and where playback is.
///
/// Song time comes only from `PlaybackEngine`. `tick()` copies it once per screen refresh while the song plays; nothing
/// else moves it (rule A1).
@MainActor
@Observable
final class SongPlayer {
    enum Audio: Equatable {
        case checking
        case ready
        /// The song's audio is not on this phone, or is not the file the tab was made from. It is never played (RC-19).
        case unavailable
    }

    let song: Song
    /// The tab and the user's edits: each is saved to the cloud and can be undone (US-11, P6-05).
    let editor: TabEditor
    var data: TabData { editor.data }
    /// The note whose editor is open.
    var editingNoteID: String?
    /// The chord whose picker is open.
    var editingChordID: String?
    /// The chord whose finger diagram is open (US-08).
    var viewingChordID: String?

    var instrument: Instrument {
        didSet {
            editingNoteID = nil
            editingChordID = nil
            viewingChordID = nil
            layout = TabLayout(data: data, instrument: instrument)
            activeRow = layout.rowIndex(at: time)
        }
    }
    private(set) var layout: TabLayout
    private(set) var audio = Audio.checking
    private(set) var engine: PlaybackEngine?
    /// The song time of the last screen refresh.
    private(set) var time: TimeInterval = 0
    /// The row the playhead is on. It changes far less often than `time`, so rows watch this one.
    private(set) var activeRow = 0
    /// True once playback has started, so the playhead stays visible while paused.
    private(set) var hasStarted = false
    /// True while the user has scrolled away and the tab is not following.
    var followPaused = false

    /// Counts the times song time leapt while playing (a tap to jump, a loop starting over), so
    /// the tab can bring the playhead back with one scroll instead of following it smoothly (#184).
    private(set) var leaps = 0
    /// Counts jumps made with the slider, so the tab can scroll to where it landed.
    private(set) var jumps = 0
    private var resumeAfterScrub = false

    /// The speeds offered, in percent (US-13).
    static let speeds = [50, 60, 70, 75, 80, 90, 100]
    /// Kept here so the choice survives the engine being reopened.
    private(set) var speed = 100

    /// The part being repeated.
    private(set) var loop: Range<TimeInterval>?
    /// The bar chosen as A, while the user has not yet chosen B.
    private(set) var loopStart: TabBar?

    var isPlaying: Bool { engine?.isPlaying ?? false }

    // MARK: - Editing notes (US-11)

    var notes: [TabNote] { instrument.tab(in: data)?.notes ?? [] }

    var editingNote: TabNote? { editingNoteID.flatMap { id in notes.first { $0.id == id } } }

    /// Applies one edit to the shown instrument's notes. The tab redraws at once, and the edit is saved.
    func edit(_ change: (NoteEdits, inout TabData) -> Void) {
        var next = data
        change(NoteEdits(instrument: instrument), &next)
        apply(next)
    }

    var editingChord: TabChord? { editingChordID.flatMap { id in data.chords.first { $0.id == id } } }
    var viewingChord: TabChord? { viewingChordID.flatMap { id in data.chords.first { $0.id == id } } }

    /// Gives a chord a new name. The chord line above the tab shows it at once.
    func renameChord(_ id: String, to name: String) {
        var next = data
        ChordEdits.rename(id, to: name, in: &next)
        apply(next)
    }

    var canUndo: Bool { editor.canUndo }

    /// Takes back the newest edit, of either instrument or the chords. The tab redraws, and the change is saved.
    func undo() {
        editingNoteID = nil
        editingChordID = nil
        editor.undo()
        layout = TabLayout(data: data, instrument: instrument)
    }

    private func apply(_ next: TabData) {
        guard next != data else { return }
        editor.change(to: next)
        layout = TabLayout(data: data, instrument: instrument)
    }

    /// Adds an open-string note on the beat nearest `time` and opens its editor. A bass note gets two beats, a guitar
    /// note one, never running into the next note on that string.
    func addNote(string: Int, near time: Double) {
        let beats = data.beats.sorted()
        let start = beats.min { abs($0 - time) < abs($1 - time) }.flatMap { abs($0 - time) < 1 ? $0 : nil } ?? time
        let beat = beats.first { $0 > start + 0.01 }.map { $0 - start } ?? 0.5
        var added: String?
        edit { edits, data in
            added = edits.add(string: string, at: start, length: beat * (instrument == .bass ? 2 : 1), in: &data)
        }
        editingNoteID = added
    }

    private let makeStore: @Sendable () throws -> LocalAudioStore

    init(
        song: Song, editor: TabEditor, instrument: Instrument,
        makeStore: @escaping @Sendable () throws -> LocalAudioStore = { try LocalAudioStore.app.get() }
    ) {
        self.song = song
        self.editor = editor
        self.instrument = instrument
        self.makeStore = makeStore
        layout = TabLayout(data: editor.data, instrument: instrument)
    }

    /// Opens the song's local audio, only if its fingerprint is the one the tab was made from (rule A4).
    func load() async {
        guard engine == nil else { return }
        do {
            let store = try makeStore()
            #if DEBUG
                await SampleSong.installAudio(for: song.id, into: store)
            #endif
            guard await store.matches(songID: song.id, sha256: data.audioSha256),
                let stored = try await store.lookup(songID: song.id)
            else {
                audio = .unavailable
                return
            }
            // The screen may have closed while the file was being checked.
            guard !Task.isCancelled else { return }
            let engine = try PlaybackEngine(url: stored.url)
            engine.extraDelay = SoundDelay.seconds()
            engine.setRate(Double(speed) / 100)
            engine.setLoop(loop)
            engine.seek(to: time)
            self.engine = engine
            audio = .ready
        } catch {
            audio = .unavailable
        }
    }

    /// Reads the clock. The view calls this once per screen refresh while playing, and after anything that moves it.
    func tick() {
        guard let engine else { return }
        let previous = time
        time = engine.currentSongTime()
        // Playing only moves song time forward, so going back is a loop starting over. A jump forward is counted where
        // it is made (`jump(to:)`): a slow refresh can't be mistaken for one.
        if engine.isPlaying, time < previous - 0.05 { leaps += 1 }
        let row = layout.rowIndex(at: time)
        if row != activeRow { activeRow = row }
    }

    func togglePlayback() {
        guard let engine else { return }
        engine.toggle()
        if engine.isPlaying {
            hasStarted = true
            // Pressing Play goes back to following the song.
            followPaused = false
        }
        tick()
    }

    /// Slows the song or returns it to full speed. The pitch and the tab stay as they are.
    func setSpeed(_ percent: Int) {
        speed = percent
        engine?.setRate(Double(percent) / 100)
        tick()
    }

    /// The A-B button: the first press marks the current bar as A, the second marks it as B and starts repeating from
    /// A to B, and the third clears the loop.
    func toggleLoop() {
        guard let engine else { return }
        tick()
        let bar = layout.bar(at: time)
        if loop != nil {
            loop = nil
        } else if let first = loopStart {
            // B may be chosen earlier in the song than A.
            loop = min(first.start, bar.start)..<max(first.end, bar.end)
            loopStart = nil
        } else {
            loopStart = bar
            return
        }
        engine.setLoop(loop)
        tick()
    }

    /// A tap on a note or bar: play from there.
    func jump(to songTime: TimeInterval) {
        guard let engine else { return }
        engine.seek(to: songTime)
        engine.play()
        hasStarted = true
        followPaused = false
        // One leap, even when `tick` also sees the time go back.
        let counted = leaps
        tick()
        leaps = counted + 1
    }

    /// The slider is being dragged: the sound waits while the playhead moves with the finger.
    func beginScrub() {
        resumeAfterScrub = isPlaying
        engine?.pause()
    }

    func scrub(to songTime: TimeInterval) {
        guard let engine else { return }
        engine.seek(to: songTime)
        hasStarted = true
        tick()
        if !engine.isPlaying { jumps += 1 }
    }

    func endScrub() {
        // Dragged to the very end, the song stays there. Playing from there would start it over.
        if resumeAfterScrub, let engine, engine.currentSongTime() < engine.duration - 0.05 { engine.play() }
        resumeAfterScrub = false
        followPaused = false
        tick()
    }

    /// Leaving the screen stops the song and lets go of the audio hardware.
    func close() {
        tick()
        engine?.close()
        engine = nil
        audio = .checking
    }

    /// The notes of a row that are sounding at a song time.
    static func sounding(in row: TabRow, at time: TimeInterval) -> [(column: TabColumn, note: TabNote)] {
        row.columns.flatMap { column in
            column.notes
                .filter { $0.startTime <= time && time < $0.startTime + $0.duration }
                .map { (column, $0) }
        }
    }
}
