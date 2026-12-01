import XCTest

/// Throwaway: proves the ios-tests check fails on a broken test. This PR is never merged.
final class ThrowawayRedDemoTests: XCTestCase {
    func testThisBrokenTestMustFailTheCheck() {
        XCTAssertEqual(2 + 2, 5, "deliberately broken to show the iOS check failing")
    }
}
