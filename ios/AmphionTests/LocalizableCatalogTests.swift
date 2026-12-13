import XCTest

@testable import Amphion

/// The String Catalog, `App/Localizable.xcstrings`, holds every user-facing string (P8-02). Elijah reviews the wording
/// there, so these tests read it from the source tree. Refill it with `tools/sync-strings.sh` after changing text.
final class LocalizableCatalogTests: XCTestCase {
    private static let catalogURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "App/Localizable.xcstrings")

    private func keys() throws -> [String] {
        let data = try Data(contentsOf: Self.catalogURL)
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(catalog["sourceLanguage"] as? String, "en")
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])
        return Array(strings.keys)
    }

    /// POLICY.md, User-facing language: users never see machine-learning or internal words.
    func testNoStringUsesMachineLearningOrInternalWords() throws {
        let banned = [
            "model", "models", "stem", "stems", "inference", "neural", "confidence", "pipeline", "Firebase",
            "Firestore", "chunk", "chunks",
        ]
        let pattern = "\\b(" + banned.joined(separator: "|") + ")\\b"
        let jargon = try NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        let all = try keys()
        XCTAssertGreaterThan(all.count, 300, "The catalog looks empty. Run tools/sync-strings.sh.")
        let found = all.filter { jargon.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil }
        XCTAssertEqual(found, [], "User-facing text uses internal words")
    }

    /// Strings built in models and services are in the catalog too, not only SwiftUI's text literals.
    func testTheCatalogHoldsStringsBuiltInModelsAndServices() throws {
        let all = Set(try keys())
        let expected = [
            // SongDetail, with its number as a format specifier.
            "%lld BPM",
            "%lld cents flat",
            "Tuning is how far the recording sits from standard pitch. This one is %lld cents flat (100 cents is one "
                + "fret). Standard tuning still works; tune slightly down to match the recording exactly.",
            // AudioImportError.
            "Amphion can't open this file. Try an MP3, M4A, or WAV up to 4:05.",
            "This song is %@. Amphion can take songs up to 4:05 right now. Choose a shorter MP3, M4A, or WAV.",
            // AuthFailure, UploadFailure, RecordingModel, LegalPage, TabLayout and ChordShapes.
            "Too many tries. Wait a few minutes, then try again.",
            "Upload didn't finish. Your song is safe on this iPhone.",
            "Recording stopped because you left this screen.",
            "Draft: this text is not final yet and may change before Amphion's release.",
            "Beat %lld: %@",
            "%@, open position",
        ]
        for key in expected {
            XCTAssertTrue(all.contains(key), "Missing from the catalog: \(key)")
        }
    }

    /// The catalog's English keys are the text users see, so a model's string reads the same as its key.
    func testModelStringsReadTheSameAsTheirKeys() {
        XCTAssertEqual(
            AudioImportError.unsupportedType.message, "Amphion can't open this file. Try an MP3, M4A, or WAV up to 4:05.")
        XCTAssertEqual(AuthFailure.tooManyAttempts.message, "Too many tries. Wait a few minutes, then try again.")
        XCTAssertEqual(Instrument.bass.missingPartTitle, "No bass part found")
        XCTAssertEqual(SongStatus.processing.title, "Processing")
    }
}
