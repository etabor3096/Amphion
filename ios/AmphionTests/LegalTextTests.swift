import XCTest
@testable import Amphion

final class LegalTextTests: XCTestCase {
    func testTheTermsSayUsersNeedTheRightToUseTheirAudio() {
        let terms = LegalPage.terms.sections.map(\.body).joined(separator: " ")
        XCTAssertTrue(terms.contains("You must have the right to use any audio you record or upload to Amphion."))
    }

    func testBothPagesHaveATitleAnIntroAndSections() {
        XCTAssertEqual(LegalPage.allCases.map(\.title), ["Terms of Use", "Privacy Policy"])
        for page in LegalPage.allCases {
            XCTAssertFalse(page.intro.isEmpty, page.title)
            XCTAssertFalse(page.sections.isEmpty, page.title)
            XCTAssertTrue(page.sections.allSatisfy { !$0.heading.isEmpty && !$0.body.isEmpty }, page.title)
        }
    }

    func testThePrivacyPolicyGivesTheRealRecordingLimit() {
        let privacy = LegalPage.privacy.sections.map(\.body).joined(separator: " ")
        XCTAssertTrue(privacy.contains("reach the 4:05 limit"), privacy)
        XCTAssertFalse(privacy.contains("3-minute"))
    }

    func testTheTextIsMarkedDraftUntilOD07IsDecided() {
        XCTAssertTrue(LegalPage.draftNotice.hasPrefix("Draft:"))
    }
}
