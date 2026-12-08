#if DEBUG
import Foundation

/// The cloud for UI tests that use the stand-in account (`-uitest-signed-in`): songs live in memory for the run, and an
/// upload takes about a second. With `-uitest-upload-fails`, the first upload fails as if the connection dropped.
@MainActor
final class StandInSongCloud: SongCloud {
    private var songs: [Song] = []
    private var watchers: [UUID: @MainActor ([Song]) -> Void] = [:]
    private var failNextUpload = ProcessInfo.processInfo.arguments.contains("-uitest-upload-fails")

    func createSong(_ draft: SongDraft, owner: String) {
        let song = Song(
            id: draft.audio.songID, title: draft.name, artist: draft.artist, status: .processing,
            duration: draft.audio.duration, audioSha256: draft.audio.sha256, createdAt: Date())
        songs.insert(song, at: 0)
        for watcher in watchers.values { watcher(songs) }
    }

    func upload(_ audio: StoredAudio, owner: String, progress: @escaping @MainActor (Double) -> Void)
        async throws(UploadFailure)
    {
        for step in 1...4 {
            try? await Task.sleep(for: .milliseconds(250))
            progress(Double(step) / 4)
            if failNextUpload, step == 2 {
                failNextUpload = false
                throw .offline
            }
        }
    }

    func watchSongs(owner: String, onChange: @escaping @MainActor ([Song]) -> Void) -> SongWatch {
        let id = UUID()
        watchers[id] = onChange
        onChange(songs)
        return StandInWatch { [weak self] in self?.watchers[id] = nil }
    }
}

private final class StandInWatch: SongWatch {
    private let onStop: () -> Void
    init(onStop: @escaping () -> Void) { self.onStop = onStop }
    func stop() { onStop() }
}
#endif
