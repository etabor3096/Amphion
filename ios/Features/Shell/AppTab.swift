/// The bottom tab bar's tabs, in order (SDD 6.1).
enum AppTab: CaseIterable, Sendable {
    case library, addSong, settings

    var title: String {
        switch self {
        case .library: "Library"
        case .addSong: "Add Song"
        case .settings: "Settings"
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
