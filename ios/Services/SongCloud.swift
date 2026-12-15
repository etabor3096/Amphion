import Foundation

/// Why an upload stopped. Either way the local copy is kept, so the user can try again (P3-05).
enum UploadFailure: Error, Equatable {
    case offline
    case other

    var message: String {
        switch self {
        case .offline: String(localized: "Upload stopped: no connection. Your song is safe on this iPhone.")
        case .other: String(localized: "Upload didn't finish. Your song is safe on this iPhone.")
        }
    }
}

/// Stops a live list of songs.
@MainActor
protocol SongWatch: AnyObject {
    func stop()
}

/// The user's songs in the cloud (`firebase/SCHEMA.md`). The app writes a song's record and uploads its audio; the
/// processing service takes it from there (DD-05). The app never calls that service itself.
@MainActor
protocol SongCloud: AnyObject {
    /// Creates `users/{owner}/songs/{songID}` with status Processing. The write is queued on the phone, so it lands even
    /// if the connection drops, and the song shows in the Library at once.
    func createSong(_ draft: SongDraft, owner: String)
    /// Sends the stored file, unchanged, to `uploads/{owner}/{songID}`. Storing it starts processing.
    func upload(_ audio: StoredAudio, owner: String, progress: @escaping @MainActor (Double) -> Void)
        async throws(UploadFailure)
    /// Retry for a Failed song: sets it back to Processing (the only status change the rules allow the app). Returns
    /// once the server has the change, so the audio sent next never arrives while the song still reads Failed (P4-04).
    func retryProcessing(songID: String, owner: String) async throws(UploadFailure)
    /// A Ready song's whole tab, read from the server, and how it is chunked. Throws rather than return part of a tab
    /// (RC-09).
    func tab(songID: String, owner: String) async throws -> StoredTab
    /// Writes the user's edits (US-11, P6-05): the new `notes` or `chords` of each changed chunk, and the song's new
    /// `flaggedCount` (how many notes and chords still show a "?", `TabData.flaggedCount`), in one write. Queued on the
    /// phone like `createSong`, so edits made offline are sent when the connection returns.
    func saveTab(_ edits: [ChunkEdit], flaggedCount: Int, songID: String, owner: String)
    /// Saves a new name and artist (US-03). Queued on the phone like `createSong`.
    func updateDetails(_ details: SongDetailsEdit, songID: String, owner: String)
    /// Deletes the song's record and its tab, and its artwork and any upload left in Storage (US-03, RC-17). The record
    /// is queued on the phone like `createSong`.
    func deleteSong(songID: String, owner: String)
    /// The owner's songs, newest first, now and after every change.
    func watchSongs(owner: String, onChange: @escaping @MainActor ([Song]) -> Void) -> SongWatch

    // Folders (US-16, P7-03). Every write is queued on the phone like `createSong`.

    /// The owner's folders, oldest first, now and after every change.
    func watchFolders(owner: String, onChange: @escaping @MainActor ([SongFolder]) -> Void) -> SongWatch
    /// Creates `users/{owner}/folders/{id}` and returns the new folder's ID.
    func createFolder(named name: String, owner: String) -> String
    func renameFolder(_ folderID: String, to name: String, owner: String)
    /// Deletes the folder and, in the same write, moves the given songs out of it to All Songs. Songs are never deleted.
    func deleteFolder(_ folderID: String, movingOut songIDs: [String], owner: String)
    /// Puts the song in the folder, or in none for `nil` (DD-11: one folder per song).
    func moveSong(_ songID: String, to folderID: String?, owner: String)

    // Artwork (US-18, RC-17, DD-13).

    /// Stores the song's picture, a JPEG of at most 1 MB, at `artwork/{owner}/{songID}`, then sets the record's
    /// `artworkUpdatedAt` to `updatedAt` (queued on the phone like `createSong`), so another iPhone fetches the picture
    /// only once it is there.
    func uploadArtwork(_ jpeg: Data, songID: String, owner: String, updatedAt: Date) async throws(UploadFailure)
    /// Back to the generated art: clears `artworkUpdatedAt` (queued) and deletes the stored picture.
    func resetArtwork(songID: String, owner: String)
    /// The song's stored picture.
    func artwork(songID: String, owner: String) async throws -> Data
}

extension StoredAudio {
    /// The type Storage records for the upload. The security rules accept only these (`firebase/storage.rules`).
    var contentType: String {
        switch AudioFileType(fileExtension: url.pathExtension) {
        case .mp3: "audio/mpeg"
        case .wav: "audio/wav"
        case .m4a, nil: "audio/mp4"
        }
    }
}
