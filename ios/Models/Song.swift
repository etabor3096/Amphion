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
}
