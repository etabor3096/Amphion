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
