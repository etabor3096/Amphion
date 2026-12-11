import XCTest

/// Drives the running app: tab switching and the Appearance setting (P2-01).
@MainActor
final class AppShellUITests: XCTestCase {
    private let app = XCUIApplication.signedIn()
    private let tabs = ["Library", "Add Song", "Settings"]
    /// The demo's background colors, as drawn on screen.
    private let lightBackground = [0xF7, 0xF4, 0xEE]
    private let darkBackground = [0x11, 0x10, 0x0E]

    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testThreeTabsSwitchScreens() {
        app.launch()
        for name in tabs + ["Library"] {
            open(name)
            XCTAssertEqual(app.staticTexts.matching(identifier: "screen-title").count, 1)
            XCTAssertTrue(app.tabBars.buttons[name].isSelected)
        }
    }

    /// The saved choice applies at once and after a relaunch. The device stays light, so this does not depend on the
    /// simulator switching its own look (see the next test).
    func testAppearanceAppliesImmediatelyAndStaysAfterRelaunch() {
        restoreDeviceAppearanceAfterTheTest()
        XCUIDevice.shared.appearance = .light

        app.launch()
        open("Settings")
        choose("Light")
        assertBackground(lightBackground, "Light")
        choose("Dark")
        assertBackground(darkBackground, "Dark applies at once")

        app.terminate()
        app.launch()
        assertBackground(darkBackground, "Dark is still applied after a relaunch")
        open("Settings")
        XCTAssertTrue(appearanceButton("Dark").isSelected)

        choose("System")
        assertBackground(lightBackground, "System follows the light device setting")

        choose("Light")
        app.terminate()
        app.launch()
        assertBackground(lightBackground, "Light is still applied after a relaunch")
        open("Settings")
        XCTAssertTrue(appearanceButton("Light").isSelected)
        choose("System")
    }

    /// System follows the device while the app is open, and Light ignores it. This needs a simulator that really
    /// switches its look when asked. The hosted macOS runner's iOS 26.5 simulator did not (its status bar stayed light
    /// for 30 s), so there the test is skipped with a reason, not failed. It runs on a Mac.
    func testSystemFollowsTheDeviceAndLightIgnoresIt() throws {
        restoreDeviceAppearanceAfterTheTest()
        try skipUnlessTheSimulatorSwitchesAppearance()
        let device = XCUIDevice.shared
        device.appearance = .light

        app.launch()
        open("Settings")
        choose("System")
        assertBackground(lightBackground, "System follows the light device setting")
        device.appearance = .dark
        assertBackground(darkBackground, "System follows a change made while the app is open", seconds: 15)
        device.appearance = .light
        assertBackground(lightBackground, "and changes back", seconds: 15)

        choose("Light")
        device.appearance = .dark
        assertBackgroundStays(lightBackground, "Light ignores the device setting")

        app.terminate()
        app.launch()
        assertBackground(lightBackground, "Light is still applied after a relaunch on a dark device")
        assertBackgroundStays(lightBackground, "and stays applied")
        open("Settings")
        XCTAssertTrue(appearanceButton("Light").isSelected)
        choose("System")
    }

    /// A teardown block, because `defer` doesn't run when a failed assertion stops the test.
    private func restoreDeviceAppearanceAfterTheTest() {
        let original = XCUIDevice.shared.appearance
        addTeardownBlock { @MainActor in
            XCUIDevice.shared.appearance = original
        }
    }

    /// Asks the simulator for dark and checks the iOS Settings app, which follows the device and not this app, really
    /// turned dark. Skips the test when it did not, so a simulator limit is not reported as an app bug.
    private func skipUnlessTheSimulatorSwitchesAppearance() throws {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        XCUIDevice.shared.appearance = .dark
        settings.launch()
        var seen: [Int] = []
        for _ in 0..<40 {
            seen = edgePixel()
            if let first = seen.first, first < 0x60 { break }
            Thread.sleep(forTimeInterval: 0.25)
        }
        settings.terminate()
        XCUIDevice.shared.appearance = .light
        try XCTSkipUnless(
            (seen.first ?? 0xFF) < 0x60,
            "This simulator did not switch to dark when asked (iOS Settings pixel \(seen)), so following the device cannot be tested here.")
    }

    /// Saves each screen in light and dark when SCREENSHOT_DIR is set (see ios/README.md).
    func testCaptureScreenshots() throws {
        let folder = try XCTUnwrapOrSkip(ProcessInfo.processInfo.environment["SCREENSHOT_DIR"])
        app.launch()
        for look in ["Light", "Dark"] {
            open("Settings")
            choose(look)
            for name in tabs {
                open(name)
                Thread.sleep(forTimeInterval: 1)
                let file = "\(name.lowercased().replacingOccurrences(of: " ", with: "-"))-\(look.lowercased())-after.png"
                try XCUIScreen.main.screenshot().pngRepresentation
                    .write(to: URL(filePath: folder).appending(path: file))
            }
        }
        open("Settings")
        choose("System")
    }

    private func XCTUnwrapOrSkip(_ value: String?) throws -> String {
        guard let value else { throw XCTSkip("SCREENSHOT_DIR is not set") }
        return value
    }

    private func open(_ tab: String) {
        let button = app.tabBars.buttons[tab]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        let title = app.staticTexts.matching(identifier: "screen-title").firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, tab)
    }

    private func appearanceButton(_ name: String) -> XCUIElement {
        app.segmentedControls.buttons[name]
    }

    private func choose(_ name: String) {
        XCTAssertTrue(appearanceButton(name).waitForExistence(timeout: 5))
        appearanceButton(name).tap()
        // The selection shows a frame later now that Settings sits in a navigation stack, so wait for it.
        let selected = expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: appearanceButton(name))
        wait(for: [selected], timeout: 5)
    }

    /// Reads a pixel at the left edge, halfway down, where only the screen's background is drawn.
    /// `seconds` is how long a change may take to show. The default suits a Mac; a hosted CI runner is much slower.
    private func assertBackground(_ expected: [Int], _ message: String, seconds: Double = 5, line: UInt = #line) {
        var seen: [Int] = []
        for _ in 0..<Int(seconds * 4) {
            seen = edgePixel()
            if isColor(seen, expected) { return }
            Thread.sleep(forTimeInterval: 0.25)
        }
        let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screen.name = "background-never-matched"
        screen.lifetime = .keepAlways
        add(screen)
        XCTFail("\(message): background is \(seen), expected \(expected) after \(seconds) s", line: line)
    }

    /// For a color that must not change. Waits long enough for a change to have shown, then checks several times.
    private func assertBackgroundStays(_ expected: [Int], _ message: String, line: UInt = #line) {
        Thread.sleep(forTimeInterval: 2)
        for _ in 0..<5 {
            let seen = edgePixel()
            guard isColor(seen, expected) else {
                return XCTFail("\(message): background is \(seen), expected \(expected)", line: line)
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    private func isColor(_ seen: [Int], _ expected: [Int]) -> Bool {
        !seen.isEmpty && zip(seen, expected).allSatisfy { abs($0 - $1) <= 3 }
    }

    private func edgePixel() -> [Int] {
        guard let image = XCUIScreen.main.screenshot().image.cgImage,
            let pixel = image.cropping(to: CGRect(x: 6, y: image.height / 2, width: 1, height: 1)),
            let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return [] }
        var bytes = [UInt8](repeating: 0, count: 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        return drawn ? bytes.prefix(3).map(Int.init) : []
    }
}
