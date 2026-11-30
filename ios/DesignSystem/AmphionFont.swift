import CoreText
import Foundation

/// The demo's fonts, Fraunces and Outfit (SIL Open Font License, see `Fonts/`). The files are the Latin subsets the
/// demo ships; iOS falls back to a system font for other characters.
enum AmphionFont: String, CaseIterable, Sendable {
    case frauncesSemiBold = "fraunces-600"
    case frauncesBold = "fraunces-700"
    case outfitRegular = "outfit-400"
    case outfitMedium = "outfit-500"
    case outfitSemiBold = "outfit-600"

    var postScriptName: String {
        switch self {
        case .frauncesSemiBold: "Fraunces-SemiBold"
        case .frauncesBold: "Fraunces-Bold"
        case .outfitRegular: "Outfit-Regular"
        case .outfitMedium: "Outfit-Medium"
        case .outfitSemiBold: "Outfit-SemiBold"
        }
    }

    /// Call once at launch, before any view uses a font.
    static func registerAll(in bundle: Bundle = .main) {
        for font in allCases {
            guard let url = bundle.url(forResource: font.rawValue, withExtension: "ttf") else {
                assertionFailure("Missing font file \(font.rawValue).ttf")
                continue
            }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}
