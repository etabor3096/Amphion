import Foundation

/// The user's own correction for headphones that play late, on top of the delay iOS reports (US-12). A positive value
/// holds the highlight back; a negative one moves it earlier.
enum SoundDelay {
    static let storageKey = "soundDelayMilliseconds"
    static let range: ClosedRange<Double> = -300...300
    static let step = 10.0

    static func seconds(in defaults: UserDefaults = .standard) -> TimeInterval {
        min(max(defaults.double(forKey: storageKey), range.lowerBound), range.upperBound) / 1000
    }

    static func label(_ milliseconds: Double) -> String {
        let value = Int(milliseconds.rounded())
        return value > 0 ? String(localized: "+\(value) ms") : String(localized: "\(value) ms")
    }
}
