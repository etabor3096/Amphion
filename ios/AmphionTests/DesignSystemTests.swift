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

    func testEveryFontIsBundledAndRegistered() {
        for font in AmphionFont.allCases {
            XCTAssertEqual(UIFont(name: font.postScriptName, size: 12)?.fontName, font.postScriptName)
        }
    }
}
