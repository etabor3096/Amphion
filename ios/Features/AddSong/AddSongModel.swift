import Foundation
import Observation

/// A file that passed the checks and is kept on this phone.
struct ImportedSong: Equatable, Sendable {
    /// The picked file's name without its extension.
    let name: String
    let audio: StoredAudio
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
    /// The last accepted file. Nothing uses it further until the review step is built (P3-04), so accepting another
    /// file deletes it. A file still here when the app quits stays on the phone.
    private(set) var imported: ImportedSong?

    private let makeStore: @Sendable () throws -> LocalAudioStore

    init(makeStore: @escaping @Sendable () throws -> LocalAudioStore = { try LocalAudioStore.app.get() }) {
        self.makeStore = makeStore
    }

    var isChecking: Bool { outcome == .checking }

    /// The text to show and to read aloud for the last file picked.
    var message: String? {
        switch outcome {
        case nil, .checking: nil
        case .added: imported.map { "\($0.name) (\(SongLength.text($0.audio.duration))) is saved on this iPhone." }
        case .rejected(let error): error.message
        }
    }

    func clearMessage() {
        if !isChecking { outcome = nil }
    }

    /// The picker itself failed, so there is no file to check.
    func pickingFailed() {
        if !isChecking { outcome = .rejected(.couldNotAdd) }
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
