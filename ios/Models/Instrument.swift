/// The two instruments a tab can be for. Guitar covers acoustic and electric (US-08).
enum Instrument: String, CaseIterable, Identifiable, Sendable {
    case guitar, bass

    /// Where Settings keeps the instrument a song opens on.
    static let defaultStorageKey = "defaultInstrument"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .guitar: String(localized: "Guitar")
        case .bass: String(localized: "Bass")
        }
    }

    /// The string labels from the highest-pitched string (number 1) down, as a tab is drawn.
    var stringLabels: [String] {
        switch self {
        case .guitar: ["e", "B", "G", "D", "A", "E"]
        case .bass: ["G", "D", "A", "E"]
        }
    }

    /// The strings as VoiceOver says them, in the same order.
    var stringNames: [String] {
        switch self {
        case .guitar: [String(localized: "High E"), "B", "G", "D", "A", String(localized: "Low E")]
        case .bass: ["G", "D", "A", "E"]
        }
    }

    /// Shown instead of an empty tab (US-08).
    var missingPartTitle: String {
        switch self {
        case .guitar: String(localized: "No guitar part found")
        case .bass: String(localized: "No bass part found")
        }
    }

    var missingPartMessage: String {
        switch self {
        case .guitar: String(localized: "Amphion couldn't hear a guitar in this recording.")
        case .bass: String(localized: "Amphion couldn't hear a bass in this recording.")
        }
    }

    func tab(in data: TabData) -> InstrumentTab? {
        switch self {
        case .guitar: data.guitar
        case .bass: data.bass
        }
    }
}
