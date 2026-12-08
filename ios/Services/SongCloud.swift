import Foundation

/// Why an upload stopped. Either way the local copy is kept, so the user can try again (P3-05).
enum UploadFailure: Error, Equatable {
    case offline
    case other

    var message: String {
        switch self {
        case .offline: "Upload stopped: no connection. Your recording is safe on this iPhone."
        case .other: "Upload didn't finish. Your recording is safe on this iPhone."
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
    /// The owner's songs, newest first, now and after every change.
    func watchSongs(owner: String, onChange: @escaping @MainActor ([Song]) -> Void) -> SongWatch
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
