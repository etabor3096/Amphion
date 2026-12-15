import SwiftUI
import UIKit

/// The demo's palette (`demo/src/index.css`, `.app-page`). A test reads that file and fails if the two differ.
/// Raw values are the CSS names without the `--color-` prefix.
enum ColorToken: String, CaseIterable, Sendable {
    case background
    case surface
    case surfaceRaised = "surface-raised"
    case primary
    case primaryHover = "primary-hover"
    case secondary
    case text
    case muted
    case border
    case success
    case warning
    case error

    var light: UInt32 {
        switch self {
        case .background: 0xF7F4EE
        case .surface: 0xFFFDF8
        case .surfaceRaised: 0xFFFFFF
        case .primary: 0xE8621A
        case .primaryHover: 0xD65310
        case .secondary: 0xF2A65A
        case .text: 0x191714
        case .muted: 0x6F6A62
        case .border: 0xDED8CD
        case .success: 0x2E7D5B
        case .warning: 0xB86A12
        case .error: 0xC7463A
        }
    }

    var dark: UInt32 {
        switch self {
        case .background: 0x11100E
        case .surface: 0x1C1A17
        case .surfaceRaised: 0x24211D
        case .primary: 0xF47A32
        case .primaryHover: 0xFF8B48
        case .secondary: 0xF2A65A
        case .text: 0xF8F4EC
        case .muted: 0xAAA399
        case .border: 0x38342E
        case .success: 0x58B88A
        case .warning: 0xF0A24A
        case .error: 0xF06A5F
        }
    }

    /// Follows the light or dark appearance of the view it is drawn in.
    var uiColor: UIColor {
        let (light, dark) = (light, dark)
        return UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        }
    }

    var color: Color {
        Color(uiColor: uiColor)
    }
}

extension UIColor {
    fileprivate convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// Shades of the demo's orange and status colors that keep text readable (RC-12, P8-01). Text needs a contrast of at
/// least 4.5:1 with what is behind it. The demo's orange on cream reaches about 3.4:1, and white on either look's orange
/// less, so text in these colors, and fills behind white text, use these shades. Lines, tints and large shapes keep the
/// demo's colors. The orange text also stays readable on the gray glass of system bar buttons, which tint with it.
/// `DesignSystemTests` checks every pair.
enum ReadableColor: CaseIterable, Sendable {
    /// Orange text on the background or a surface.
    case primary
    /// Orange behind white text or symbols, such as the main buttons.
    case primaryFill
    /// Error text.
    case error
    /// Warning text, and the fill behind a white "?".
    case warning
    case warningFill
    /// Success text.
    case success

    var light: UInt32 {
        switch self {
        case .primary, .primaryFill: 0xA8400C
        case .error: 0xB23A2F
        case .warning, .warningFill: 0x8F520D
        case .success: 0x276B4E
        }
    }

    var dark: UInt32 {
        switch self {
        case .primary: 0xFF9A5C
        case .primaryFill: 0xA8400C
        case .error: ColorToken.error.dark
        case .warning: ColorToken.warning.dark
        case .warningFill: 0x8F520D
        case .success: ColorToken.success.dark
        }
    }

    var uiColor: UIColor {
        let (light, dark) = (light, dark)
        return UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        }
    }

    var color: Color { Color(uiColor: uiColor) }

    /// The WCAG contrast ratio between two colors, from 1 to 21.
    static func contrast(_ first: UInt32, _ second: UInt32) -> Double {
        func luminance(_ rgb: UInt32) -> Double {
            func channel(_ shift: UInt32) -> Double {
                let value = Double((rgb >> shift) & 0xFF) / 255
                return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        }
        let (a, b) = (luminance(first), luminance(second))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}
