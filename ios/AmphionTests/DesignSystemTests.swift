import SwiftUI
import XCTest

@testable import Amphion

@MainActor
final class DesignSystemTests: XCTestCase {
    /// The demo's stylesheet, read from the checkout. Simulator tests can read the Mac's files.
    private func demoColors(inBlock selector: String) throws -> [String: UInt32] {
        let repo = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let css = try String(contentsOf: repo.appending(path: "demo/src/index.css"), encoding: .utf8)
        let start = try XCTUnwrap(css.range(of: "\n\(selector) {\n  --color-background"))
        let end = try XCTUnwrap(css.range(of: "\n}", range: start.upperBound..<css.endIndex))
        let block = String(css[start.lowerBound..<end.lowerBound])
        var colors: [String: UInt32] = [:]
        for match in block.matches(of: /--color-([a-z-]+): #([0-9a-fA-F]{6});/) {
            colors[String(match.1)] = UInt32(match.2, radix: 16)
        }
        return colors
    }

    private func tokens(_ value: (ColorToken) -> UInt32) -> [String: UInt32] {
        Dictionary(uniqueKeysWithValues: ColorToken.allCases.map { ($0.rawValue, value($0)) })
    }

    func testLightColorsMatchTheDemo() throws {
        XCTAssertEqual(tokens(\.light), try demoColors(inBlock: ".app-page"))
    }

    func testDarkColorsMatchTheDemo() throws {
        XCTAssertEqual(tokens(\.dark), try demoColors(inBlock: ".app-page[data-theme='dark']"))
    }

    func testColorsFollowTheAppearance() {
        for token in ColorToken.allCases {
            for (style, expected) in [(UIUserInterfaceStyle.light, token.light), (.dark, token.dark)] {
                let color = token.uiColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
                var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
                XCTAssertTrue(color.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
                let rgb = [red, green, blue].reduce(UInt32(0)) { $0 << 8 | UInt32(($1 * 255).rounded()) }
                XCTAssertEqual(rgb, expected, "\(token) \(style.rawValue)")
            }
        }
    }

    /// P8-01 (RC-12): text in the readable shades reaches 4.5:1 on every background it sits on, in both looks, and so
    /// does white text on the fills.
    func testReadableColorsReachFourAndAHalfToOne() {
        let backgrounds: [ColorToken] = [.background, .surface, .surfaceRaised]
        for color in [ReadableColor.primary, .error, .warning, .success] {
            for back in backgrounds {
                XCTAssertGreaterThanOrEqual(ReadableColor.contrast(color.light, back.light), 4.5, "\(color) on \(back), light")
                XCTAssertGreaterThanOrEqual(ReadableColor.contrast(color.dark, back.dark), 4.5, "\(color) on \(back), dark")
            }
        }
        for fill in [ReadableColor.primaryFill, .warningFill] {
            XCTAssertGreaterThanOrEqual(ReadableColor.contrast(fill.light, 0xFFFFFF), 4.5, "white on \(fill), light")
            XCTAssertGreaterThanOrEqual(ReadableColor.contrast(fill.dark, 0xFFFFFF), 4.5, "white on \(fill), dark")
        }
        // The check itself: the demo's orange on cream is why these exist.
        XCTAssertLessThan(ReadableColor.contrast(ColorToken.primary.light, ColorToken.background.light), 4.5)
    }

    func testEveryFontIsBundledAndRegistered() {
        for font in AmphionFont.allCases {
            XCTAssertEqual(UIFont(name: font.postScriptName, size: 12)?.fontName, font.postScriptName)
        }
    }
}
