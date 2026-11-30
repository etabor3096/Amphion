import XCTest

@testable import Amphion

@MainActor
final class AmphionTests: XCTestCase {
    func testPlaceholderSaysAmphion() {
        XCTAssertEqual(RootView.title, "Amphion")
    }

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
}
