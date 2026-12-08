/// The two instruments a tab can be for. Guitar covers acoustic and electric (US-08).
enum Instrument: String, CaseIterable, Identifiable, Sendable {
    case guitar, bass

    var id: String { rawValue }

    var title: String {
        switch self {
        case .guitar: "Guitar"
        case .bass: "Bass"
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
        case .guitar: ["High E", "B", "G", "D", "A", "Low E"]
        case .bass: ["G", "D", "A", "E"]
        }
    }

    func tab(in data: TabData) -> InstrumentTab? {
        switch self {
        case .guitar: data.guitar
        case .bass: data.bass
        }
    }
}
