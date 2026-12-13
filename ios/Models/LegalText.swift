import Foundation

/// The Terms of Use and Privacy Policy shown from Settings > About (RC-16), in plain language (RC-13). The Terms carry
/// the audio-rights statement (RISK-05). The text is the demo's `legalText.ts`, shown as a draft until Elijah approves
/// final text (OD-07). Only the recording limit differs from the demo: it reads the app's real limit (RC-07).
enum LegalPage: String, CaseIterable, Identifiable, Hashable {
    case terms, privacy

    var id: String { rawValue }

    struct Section: Hashable {
        let heading: String
        let body: String
    }

    /// Shown at the top of both pages until OD-07 is decided.
    static let draftNotice = String(localized: "Draft: this text is not final yet and may change before Amphion's release.")

    var title: String {
        switch self {
        case .terms: String(localized: "Terms of Use")
        case .privacy: String(localized: "Privacy Policy")
        }
    }

    var intro: String {
        switch self {
        case .terms: String(localized: "The rules for using Amphion, in plain words.")
        case .privacy: String(localized: "What Amphion keeps, and what it doesn't.")
        }
    }

    var sections: [Section] {
        switch self {
        case .terms: [
            Section(
                heading: String(localized: "Use audio you have the right to use"),
                body: String(
                    localized: """
                        You must have the right to use any audio you record or upload to Amphion. That means songs you \
                        wrote or played yourself, or recordings you have permission to use.
                        """)),
            Section(
                heading: String(localized: "Your tabs are just for you"),
                body: String(
                    localized: """
                        The tabs you make are private to your account. Amphion has no way to share or publish them.
                        """)),
            Section(
                heading: String(localized: "Tabs are a best guess"),
                body: String(
                    localized: """
                        Amphion listens closely, but it can get notes wrong. A ? marks a note Amphion isn't sure about. \
                        Check those by ear and fix them if you need to.
                        """)),
            Section(
                heading: String(localized: "Your account"),
                body: String(
                    localized: """
                        Keep your sign-in details to yourself. You can delete your account at any time in Settings > \
                        Account.
                        """)),
        ]
        case .privacy: [
            Section(
                heading: String(localized: "Your song audio"),
                body: String(
                    localized: """
                        When you make a tab, your audio is sent to Amphion only so it can work out the notes. As soon as \
                        that's done, or if it fails, the audio is deleted from our servers. The guitar and bass parts \
                        Amphion picks out of it are never saved either. The copy on your iPhone stays there so you can \
                        play the song back.
                        """)),
            Section(
                heading: String(localized: "What we keep"),
                body: String(
                    localized: """
                        We keep only your tab results: the notes with their string and fret, the beats, chord names, song \
                        details such as name and artist, and any edits you make. If you pick your own photo as a song's \
                        artwork, we keep that too, so it shows on every iPhone you sign in on.
                        """)),
            Section(
                heading: String(localized: "Private to you"),
                body: String(
                    localized: """
                        Your library is private. Nobody else can see your songs or tabs, and Amphion has no sharing \
                        features.
                        """)),
            Section(
                heading: String(localized: "Your microphone"),
                body: String(
                    localized: """
                        Amphion uses your microphone only while you're recording: from when you tap Record until you tap \
                        Stop or reach the \(SongLength.text(SongLength.limit)) limit. It never listens in the background.
                        """)),
        ]
        }
    }
}
