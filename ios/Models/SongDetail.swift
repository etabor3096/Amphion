import Foundation

/// A fact about the song shown above the tab: its key, tempo or tuning, with a short explanation (US-09, RC-13).
/// A value the analysis could not find is Unknown, never a guess (RC-11).
struct SongDetail: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable { case key, tempo, tuning }

    let kind: Kind
    let value: String
    let explanation: String

    var id: Kind { kind }

    var title: String {
        switch kind {
        case .key: "Key"
        case .tempo: "Tempo"
        case .tuning: "Tuning"
        }
    }

    static func all(for data: TabData) -> [SongDetail] {
        [key(data.key), tempo(data.bpm), tuning(data.tuningOffsetCents)]
    }

    private static let unknown = "Unknown"

    private static func key(_ key: String?) -> SongDetail {
        guard let key else {
            return SongDetail(
                kind: .key, value: unknown,
                explanation: "Amphion couldn't tell the key of this recording, so it's marked Unknown instead of "
                    + "guessed.")
        }
        return SongDetail(
            kind: .key, value: key,
            explanation: "The key is the group of notes and chords that feels like home for the song.")
    }

    private static func tempo(_ bpm: Double?) -> SongDetail {
        guard let bpm else {
            return SongDetail(
                kind: .tempo, value: unknown,
                explanation: "Amphion couldn't tell how fast this recording is, so it's marked Unknown instead of "
                    + "guessed.")
        }
        return SongDetail(
            kind: .tempo, value: "\(Int(bpm.rounded())) BPM",
            explanation: "BPM means beats per minute, or how fast the song is.")
    }

    /// Tuning is an offset from standard pitch, not a named tuning (DD-08). The wording is final in P8-02 (OQ-05).
    private static func tuning(_ offset: Double?) -> SongDetail {
        guard let offset else {
            return SongDetail(
                kind: .tuning, value: unknown,
                explanation: "Amphion couldn't measure the tuning in this recording, so it's marked Unknown instead "
                    + "of guessed. Start from standard tuning.")
        }
        let cents = Int(offset.rounded())
        guard abs(cents) >= 10 else {
            return SongDetail(
                kind: .tuning, value: "Standard",
                explanation: "Tuning is how far the recording sits from standard pitch. This one is very close to "
                    + "standard, so tune your instrument the usual way.")
        }
        let flat = cents < 0
        return SongDetail(
            kind: .tuning, value: "\(abs(cents)) cents \(flat ? "flat" : "sharp")",
            explanation: "Tuning is how far the recording sits from standard pitch. This one is \(abs(cents)) cents "
                + "\(flat ? "flat" : "sharp") (100 cents is one fret). Standard tuning still works; tune slightly "
                + "\(flat ? "down" : "up") to match the recording exactly.")
    }
}
