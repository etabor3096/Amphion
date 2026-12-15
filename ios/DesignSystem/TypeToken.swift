import SwiftUI

/// The demo's type scale (`demo/src/designTokens.ts`). Sizes grow with the user's Dynamic Type setting (RC-12).
enum TypeToken: CaseIterable, Sendable {
    case display, heading, subheading, bodyLarge, body, caption, label, notation

    var size: CGFloat {
        switch self {
        case .display: 40
        case .heading: 28
        case .subheading: 22
        case .bodyLarge: 17
        case .body: 15
        case .caption: 12
        case .label: 13
        case .notation: 14
        }
    }

    /// `nil` means the system monospaced font, used for chords and timing.
    var customFont: AmphionFont? {
        switch self {
        case .display, .heading: .frauncesBold
        case .subheading: .frauncesSemiBold
        case .bodyLarge, .body: .outfitRegular
        case .caption: .outfitMedium
        case .label: .outfitSemiBold
        case .notation: nil
        }
    }

    var textStyle: Font.TextStyle {
        switch self {
        case .display: .largeTitle
        case .heading: .title
        case .subheading: .title2
        case .bodyLarge: .body
        case .body: .subheadline
        case .caption: .caption
        case .label: .footnote
        case .notation: .subheadline
        }
    }
}

private struct AmphionType: ViewModifier {
    let token: TypeToken

    /// Fonts made relative to a text style, so iOS knows they follow Dynamic Type: text views and fields then grow with
    /// the user's setting, and Xcode's accessibility audit can check them (P8-01).
    func body(content: Content) -> some View {
        if let font = token.customFont {
            content.font(.custom(font.postScriptName, size: token.size, relativeTo: token.textStyle))
        } else {
            content.font(.system(token.textStyle, design: .monospaced, weight: .medium))
        }
    }
}

extension View {
    func amphionType(_ token: TypeToken) -> some View {
        modifier(AmphionType(token: token))
    }
}
