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
    let data: TabData

    var instrument: Instrument {
        didSet {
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

    var isPlaying: Bool { engine?.isPlaying ?? false }

    private let makeStore: @Sendable () throws -> LocalAudioStore

    init(
        song: Song, data: TabData, instrument: Instrument,
        makeStore: @escaping @Sendable () throws -> LocalAudioStore = { try LocalAudioStore.app.get() }
    ) {
        self.song = song
        self.data = data
        self.instrument = instrument
        self.makeStore = makeStore
        layout = TabLayout(data: data, instrument: instrument)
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
        time = engine.currentSongTime()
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
