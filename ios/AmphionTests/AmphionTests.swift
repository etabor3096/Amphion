import XCTest

@testable import Amphion

@MainActor
final class AmphionTests: XCTestCase {
    /// RC-14: iPhone only, iOS 17 or later. The tests run inside the app, so this reads the built app's Info.plist.
    func testAppIsBuiltForIPhoneFromIOS17() {
        let info = Bundle.main.infoDictionary
        XCTAssertEqual(info?["MinimumOSVersion"] as? String, "17.0")
        XCTAssertEqual(info?["UIDeviceFamily"] as? [Int], [1])
    }

    func testAppIsPortraitOnly() {
        XCTAssertEqual(
            Bundle.main.object(forInfoDictionaryKey: "UISupportedInterfaceOrientations") as? [String],
            ["UIInterfaceOrientationPortrait"]
        )
    }

    func testTabsAreLibraryAddSongSettings() {
        XCTAssertEqual(AppTab.allCases.map(\.title), ["Library", "Add Song", "Settings"])
    }

    func testSavedAppearanceValuesAndStyles() {
        XCTAssertEqual(Appearance.allCases.map(\.rawValue), ["system", "light", "dark"])
        XCTAssertEqual(Appearance.allCases.map(\.title), ["System", "Light", "Dark"])
        XCTAssertEqual(Appearance.allCases.map(\.interfaceStyle), [.unspecified, .light, .dark])
    }
}
