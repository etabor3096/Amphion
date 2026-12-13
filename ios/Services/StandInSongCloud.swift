#if DEBUG
import Foundation

/// The cloud for UI tests that use the stand-in account (`-uitest-signed-in`): songs live in memory for the run, and an
/// upload takes about a second. With `-uitest-upload-fails`, the first upload fails as if the connection dropped. With
/// `-uitest-processing-fails`, the first song sent ends Failed a moment later, as if the service had failed it (P4-04).
/// With `-uitest-failed-song-without-audio`, the list starts with one Failed song whose audio isn't on the phone.
/// The list also holds the Ready sample song (`SampleSong`), unless `-uitest-empty-library` asks for a new user's empty
/// Library. Edits to the sample's tab are kept for the run, so the song reopens with them. `-uitest-more-songs` adds three
/// older songs by different artists. Folders and artwork live in memory too; with `-uitest-artwork-upload-fails`, the first
/// artwork upload fails as if the connection dropped.
@MainActor
final class StandInSongCloud: SongCloud {
    private var songs: [Song] = StandInSongCloud.firstSongs()
    /// The sample's tab, cut into 16-bar chunks as the processing service cuts it (`pipeline/function/results.py`).
    private var sampleTab: StoredTab? = SampleSong.load().map { sample in
        let downbeats = sample.data.downbeats
        let starts = [0] + stride(from: 16, to: downbeats.count, by: 16).map { downbeats[$0] }
        return StoredTab(data: sample.data, chunking: TabChunking(starts: starts))
    }

    private static func firstSongs() -> [Song] {
        let arguments = ProcessInfo.processInfo.arguments
        var songs: [Song] = []
        if arguments.contains("-uitest-failed-song-without-audio") {
            songs.append(
                Song(
                    id: "failed-without-audio", title: "Old voice memo", artist: nil, status: .failed, duration: 95,
                    audioSha256: String(repeating: "0", count: 64), createdAt: Date()))
        }
        if !arguments.contains("-uitest-empty-library"), let sample = SampleSong.load() {
            songs.append(sample.song)
        }
        if arguments.contains("-uitest-more-songs") { songs += moreSongs() }
        return songs
    }

    /// For search, filter and sort tests (P7-04): three Ready songs saved 3, 20 and 60 days ago. Their tabs don't open.
    private static func moreSongs() -> [Song] {
        let now = Date()
        func song(_ id: String, _ title: String, _ artist: String, daysAgo: Int) -> Song {
            Song(
                id: id, title: title, artist: artist, status: .ready, duration: 180,
                audioSha256: String(repeating: "0", count: 64),
                createdAt: Calendar.current.date(byAdding: .day, value: -daysAgo, to: now) ?? now)
        }
        return [
            song("wonderwall", "Wonderwall", "Oasis", daysAgo: 3),
            song("hallelujah", "Hallelujah", "Leonard Cohen", daysAgo: 20),
            song("blackbird", "Blackbird", "The Beatles", daysAgo: 60),
        ]
    }
    private var watchers: [UUID: @MainActor ([Song]) -> Void] = [:]
    private var failNextUpload = ProcessInfo.processInfo.arguments.contains("-uitest-upload-fails")
    private var failNextProcessing = ProcessInfo.processInfo.arguments.contains("-uitest-processing-fails")
    var failNextArtwork = ProcessInfo.processInfo.arguments.contains("-uitest-artwork-upload-fails")
    /// Each song's stored picture.
    var artworks: [String: Data] = [:]

    func createSong(_ draft: SongDraft, owner: String) {
        let song = Song(
            id: draft.audio.songID, title: draft.name, artist: draft.artist, status: .processing,
            duration: draft.audio.duration, audioSha256: draft.audio.sha256, createdAt: Date(), folderID: draft.folderID)
        songs.insert(song, at: 0)
        publish()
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
        if failNextProcessing {
            failNextProcessing = false
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                self.setStatus(.failed, of: audio.songID)
            }
        }
    }

    func retryProcessing(songID: String, owner: String) async throws(UploadFailure) {
        setStatus(.processing, of: songID)
    }

    func tab(songID: String, owner: String) async throws -> StoredTab {
        guard songID == SampleSong.songID, let sampleTab else { throw TabChunkError.notReady }
        return sampleTab
    }

    func saveTab(_ edits: [ChunkEdit], flaggedCount: Int, songID: String, owner: String) {
        guard songID == SampleSong.songID, let tab = sampleTab else { return }
        sampleTab = StoredTab(data: tab.chunking.applying(edits, to: tab.data), chunking: tab.chunking)
        guard let index = songs.firstIndex(where: { $0.id == songID }) else { return }
        songs[index].flaggedCount = flaggedCount
        publish()
    }

    func updateDetails(_ details: SongDetailsEdit, songID: String, owner: String) {
        guard let index = songs.firstIndex(where: { $0.id == songID }) else { return }
        songs[index].title = details.title
        songs[index].artist = details.artist
        publish()
    }

    func deleteSong(songID: String, owner: String) {
        songs.removeAll { $0.id == songID }
        artworks[songID] = nil
        publish()
    }

    private func setArtworkDate(_ date: Date?, of songID: String) {
        guard let index = songs.firstIndex(where: { $0.id == songID }) else { return }
        songs[index].artworkUpdatedAt = date
        publish()
    }

    private func setStatus(_ status: SongStatus, of songID: String) {
        guard let index = songs.firstIndex(where: { $0.id == songID }) else { return }
        songs[index].status = status
        publish()
    }

    private func publish() {
        for watcher in watchers.values { watcher(songs) }
    }

    func watchSongs(owner: String, onChange: @escaping @MainActor ([Song]) -> Void) -> SongWatch {
        let id = UUID()
        watchers[id] = onChange
        onChange(songs)
        return StandInWatch { [weak self] in self?.watchers[id] = nil }
    }

    // Folders, in memory for the run like the songs.

    private var folders: [SongFolder] = []
    private var folderWatchers: [UUID: @MainActor ([SongFolder]) -> Void] = [:]

    private func publishFolders() {
        for watcher in folderWatchers.values { watcher(folders) }
    }

    func watchFolders(owner: String, onChange: @escaping @MainActor ([SongFolder]) -> Void) -> SongWatch {
        let id = UUID()
        folderWatchers[id] = onChange
        onChange(folders)
        return StandInWatch { [weak self] in self?.folderWatchers[id] = nil }
    }

    func createFolder(named name: String, owner: String) -> String {
        let folder = SongFolder(id: UUID().uuidString, name: name)
        folders.append(folder)
        publishFolders()
        return folder.id
    }

    func renameFolder(_ folderID: String, to name: String, owner: String) {
        guard let index = folders.firstIndex(where: { $0.id == folderID }) else { return }
        folders[index].name = name
        publishFolders()
    }

    func deleteFolder(_ folderID: String, movingOut songIDs: [String], owner: String) {
        folders.removeAll { $0.id == folderID }
        for index in songs.indices where songIDs.contains(songs[index].id) {
            songs[index].folderID = nil
        }
        publishFolders()
        publish()
    }

    func moveSong(_ songID: String, to folderID: String?, owner: String) {
        guard let index = songs.firstIndex(where: { $0.id == songID }) else { return }
        songs[index].folderID = folderID
        publish()
    }
}

extension StandInSongCloud {
    func uploadArtwork(_ jpeg: Data, songID: String, owner: String, updatedAt: Date) async throws(UploadFailure) {
        try? await Task.sleep(for: .milliseconds(300))
        if failNextArtwork {
            failNextArtwork = false
            throw .offline
        }
        artworks[songID] = jpeg
        setArtworkDate(updatedAt, of: songID)
    }

    func resetArtwork(songID: String, owner: String) {
        artworks[songID] = nil
        setArtworkDate(nil, of: songID)
    }

    func artwork(songID: String, owner: String) async throws -> Data {
        guard let data = artworks[songID] else { throw URLError(.fileDoesNotExist) }
        return data
    }
}

private final class StandInWatch: SongWatch {
    private let onStop: () -> Void
    init(onStop: @escaping () -> Void) { self.onStop = onStop }
    func stop() { onStop() }
}
#endif
