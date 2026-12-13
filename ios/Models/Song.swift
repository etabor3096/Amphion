import Foundation

/// A song's processing state. Users see exactly Processing, Ready and Failed (US-06).
enum SongStatus: String, Codable, Sendable {
    case processing, ready, failed

    var title: String {
        switch self {
        case .processing: String(localized: "Processing")
        case .ready: String(localized: "Ready")
        case .failed: String(localized: "Failed")
        }
    }
}

/// One recording or imported file and its details. The tab itself is `TabData`.
struct Song: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var artist: String?
    var status: SongStatus
    /// Seconds.
    var duration: TimeInterval
    /// The fingerprint of the file that was analyzed, to check before synced playback (RC-19).
    var audioSha256: String
    var createdAt: Date
    /// Set by the service with Ready. Nil is Unknown (RC-11).
    var key: String? = nil
    var bpm: Double? = nil
    /// The one folder the song is in, or `nil` for none: All Songs only (DD-11).
    var folderID: String? = nil
    /// How many notes and chords still show a "?" (`TabData.flaggedCount`). Set by the service with Ready, then kept
    /// current by the app as the user edits. `nil` for a song stored without it.
    var flaggedCount: Int? = nil
    /// When the user last chose a photo for the song, or `nil` while it shows its generated art (US-18, RC-17).
    var artworkUpdatedAt: Date? = nil

    /// Which photo the song shows, as whole milliseconds: `artworkUpdatedAt` survives the trip through Firestore only
    /// to the microsecond, so pictures are matched to songs by this instead of by the exact date.
    var artworkVersion: Int64? {
        artworkUpdatedAt.map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) }
    }
}

/// A song's name and artist as the user edits them (US-03, DD-12). The name is required and the artist optional; both
/// are trimmed and at most 200 characters, the limit the security rules hold them to (`firebase/SCHEMA.md`).
struct SongDetailsEdit: Equatable, Sendable {
    static let maxLength = 200

    let title: String
    /// `nil` when left blank.
    let artist: String?

    /// `nil` when the name is blank or either text is too long.
    init?(title: String, artist: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= Self.maxLength, artist.count <= Self.maxLength else { return nil }
        self.title = title
        self.artist = artist.isEmpty ? nil : artist
    }
}

/// When a song was added, as the Library shows it: Today, Yesterday, or the date (demo `addedLabel`).
enum AddedDate {
    static func label(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now))
            .day ?? 0
        if days <= 0 { return String(localized: "Today") }
        if days == 1 { return String(localized: "Yesterday") }
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        if !calendar.isDate(date, equalTo: now, toGranularity: .year) { style = style.year() }
        return date.formatted(style)
    }
}
