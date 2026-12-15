/// The bottom tab bar's tabs, in order (SDD 6.1).
enum AppTab: CaseIterable, Sendable {
    case library, addSong, settings

    var title: String {
        switch self {
        case .library: String(localized: "Library")
        case .addSong: String(localized: "Add Song")
        case .settings: String(localized: "Settings")
        }
    }

    var symbol: String {
        switch self {
        case .library: "book.closed"
        case .addSong: "plus.circle"
        case .settings: "gearshape"
        }
    }
}
