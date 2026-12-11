import Foundation

/// A song's processing state. Users see exactly Processing, Ready and Failed (US-06).
enum SongStatus: String, Codable, Sendable {
    case processing, ready, failed

    var title: String {
        switch self {
        case .processing: "Processing"
        case .ready: "Ready"
        case .failed: "Failed"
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
}

/// When a song was added, as the Library shows it: Today, Yesterday, or the date (demo `addedLabel`).
enum AddedDate {
    static func label(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now))
            .day ?? 0
        if days <= 0 { return "Today" }
        if days == 1 { return "Yesterday" }
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        if !calendar.isDate(date, equalTo: now, toGranularity: .year) { style = style.year() }
        return date.formatted(style)
    }
}
