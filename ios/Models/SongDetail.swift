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
        case .key: String(localized: "Key")
        case .tempo: String(localized: "Tempo")
        case .tuning: String(localized: "Tuning")
        }
    }

    static func all(for data: TabData) -> [SongDetail] {
        [key(data.key), tempo(data.bpm), tuning(data.tuningOffsetCents)]
    }

    private static var unknown: String { String(localized: "Unknown") }

    static func key(_ key: String?) -> SongDetail {
        guard let key else {
            return SongDetail(
                kind: .key, value: unknown,
                explanation: String(
                    localized: """
                        Amphion couldn't tell the key of this recording, so it's marked Unknown instead of guessed.
                        """))
        }
        return SongDetail(
            kind: .key, value: key,
            explanation: String(localized: "The key is the group of notes and chords that feels like home for the song."))
    }

    static func tempo(_ bpm: Double?) -> SongDetail {
        guard let bpm else {
            return SongDetail(
                kind: .tempo, value: unknown,
                explanation: String(
                    localized: """
                        Amphion couldn't tell how fast this recording is, so it's marked Unknown instead of guessed.
                        """))
        }
        return SongDetail(
            kind: .tempo, value: String(localized: "\(Int(bpm.rounded())) BPM"),
            explanation: String(localized: "BPM means beats per minute, or how fast the song is."))
    }

    /// Tuning is an offset from standard pitch, not a named tuning (DD-08). OQ-05 kept this wording (P8-02, 2026-12-12).
    /// Flat and sharp are whole sentences, not a word put into one, so each can be translated as a whole.
    private static func tuning(_ offset: Double?) -> SongDetail {
        guard let offset else {
            return SongDetail(
                kind: .tuning, value: unknown,
                explanation: String(
                    localized: """
                        Amphion couldn't measure the tuning in this recording, so it's marked Unknown instead of \
                        guessed. Start from standard tuning.
                        """))
        }
        let cents = Int(offset.rounded())
        guard abs(cents) >= 10 else {
            return SongDetail(
                kind: .tuning, value: String(localized: "Standard"),
                explanation: String(
                    localized: """
                        Tuning is how far the recording sits from standard pitch. This one is very close to standard, so \
                        tune your instrument the usual way.
                        """))
        }
        let size = abs(cents)
        if cents < 0 {
            return SongDetail(
                kind: .tuning, value: String(localized: "\(size) cents flat"),
                explanation: String(
                    localized: """
                        Tuning is how far the recording sits from standard pitch. This one is \(size) cents flat (100 \
                        cents is one fret). Standard tuning still works; tune slightly down to match the recording \
                        exactly.
                        """))
        }
        return SongDetail(
            kind: .tuning, value: String(localized: "\(size) cents sharp"),
            explanation: String(
                localized: """
                    Tuning is how far the recording sits from standard pitch. This one is \(size) cents sharp (100 \
                    cents is one fret). Standard tuning still works; tune slightly up to match the recording \
                    exactly.
                    """))
    }
}
