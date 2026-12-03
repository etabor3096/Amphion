import Foundation

/// A folder the user made. Folders are built in P7-03; until then the review step has none to offer.
struct SongFolder: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
}

/// What the review step hands to the upload step (P3-05): the stored audio and what the user typed. Nothing has been
/// sent anywhere yet.
struct SongDraft: Equatable, Sendable {
    let audio: StoredAudio
    /// Required, trimmed, never empty.
    let name: String
    /// Optional, trimmed. `nil` when left blank. The user types it; Amphion never looks it up (DD-12).
    let artist: String?
    /// Optional. `nil` means All Songs, no folder (DD-11).
    let folderID: String?

    /// `nil` until the song has a name. A name of only spaces is not a name.
    init?(audio: StoredAudio, name: String, artist: String, folderID: String?) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        self.audio = audio
        self.name = name
        self.artist = artist.isEmpty ? nil : artist
        self.folderID = folderID
    }
}
