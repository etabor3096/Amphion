import Foundation

/// A folder the user made (US-16, P7-03): `users/{uid}/folders/{id}`. A song is in at most one folder (DD-11).
struct SongFolder: Equatable, Hashable, Identifiable, Sendable {
    let id: String
    var name: String

    /// The longest name the security rules accept (`firebase/SCHEMA.md`).
    static let maxNameLength = 60

    /// The name as it would be saved: trimmed, 1 to 60 characters. `nil` otherwise.
    static func validName(_ text: String) -> String? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty || name.count > maxNameLength ? nil : name
    }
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
