import Foundation
import Observation

/// A recording or an imported file that is kept on this phone.
struct ImportedSong: Equatable, Sendable {
    /// The picked file's name without its extension, or "Recording" for a recording.
    let name: String
    let audio: StoredAudio
    /// A recording exists only in this app, so discarding it asks first.
    var isRecording = false
}

/// What Add Song is doing with the file the user picked.
@MainActor
@Observable
final class AddSongModel {
    enum Outcome: Equatable {
        case checking
        case added
        case rejected(AudioImportError)
    }

    private(set) var outcome: Outcome?
    /// The accepted file or kept recording that the review step is showing. Accepting another deletes it. One still here
    /// when the app quits stays on the phone.
    private(set) var imported: ImportedSong?
    /// The last draft the user submitted from the review step. `SongsModel` uploads it (P3-05).
    private(set) var submitted: SongDraft?

    private let makeStore: @Sendable () throws -> LocalAudioStore

    init(makeStore: @escaping @Sendable () throws -> LocalAudioStore = { try LocalAudioStore.app.get() }) {
        self.makeStore = makeStore
    }

    var isChecking: Bool { outcome == .checking }

    /// The text to show and to read aloud for the last file picked.
    var message: String? {
        switch outcome {
        case nil, .checking: nil
        case .added:
            imported.map { String(localized: "\($0.name) (\(SongLength.text($0.audio.duration))) is saved on this iPhone.") }
        case .rejected(let error): error.message
        }
    }

    /// The user chose Cancel on the review step: the audio is removed and nothing is kept.
    func discardImported() async {
        guard let previous = imported else { return }
        imported = nil
        outcome = nil
        // A file that can't be removed only takes up space, so it doesn't keep the user on the review step.
        try? await makeStore().delete(songID: previous.audio.songID)
    }

    /// The user chose Make Tab with a named song. The audio stays in the local store for the upload step (P3-05).
    func submit(_ draft: SongDraft) {
        guard draft.audio == imported?.audio else { return }
        submitted = draft
        imported = nil
        outcome = nil
    }

    func clearMessage() {
        if !isChecking { outcome = nil }
    }

    /// The picker itself failed, so there is no file to check.
    func pickingFailed() {
        if !isChecking { outcome = .rejected(.couldNotAdd) }
    }

    /// The user kept a recording made on the Record screen. It is already in the local audio store.
    func keepRecording(_ audio: StoredAudio) async {
        guard !isChecking else { return }
        if let previous = imported, previous.audio.songID != audio.songID {
            try? await makeStore().delete(songID: previous.audio.songID)
        }
        imported = ImportedSong(name: String(localized: "Recording"), audio: audio, isRecording: true)
        outcome = .added
    }

    func importFile(at url: URL) async {
        guard !isChecking else { return }
        outcome = .checking
        do {
            let store = try makeStore()
            let audio = try await AudioFileImporter(store: store).importFile(at: url)
            if let previous = imported {
                // A file that can't be removed only takes up space, so it doesn't undo adding the new one.
                try? await store.delete(songID: previous.audio.songID)
            }
            imported = ImportedSong(name: url.deletingPathExtension().lastPathComponent, audio: audio)
            outcome = .added
        } catch is CancellationError {
            outcome = nil
        } catch {
            outcome = .rejected(error as? AudioImportError ?? .couldNotAdd)
        }
    }
}
