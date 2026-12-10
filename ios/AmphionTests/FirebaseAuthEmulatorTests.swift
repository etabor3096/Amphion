import XCTest
@testable import Amphion

/// The real Firebase Auth client against the Auth emulator on this Mac (US-01).
/// Start it from `firebase/` with `npx firebase emulators:start --only auth --project demo-amphion`. Without it these
/// tests skip, unless `AMPHION_REQUIRE_AUTH_EMULATOR` is set, as CI does, so a missing emulator fails there instead.
@MainActor
final class FirebaseAuthEmulatorTests: XCTestCase {
    private var backend: FirebaseAuthBackend!
    private let password = "guitar123"

    override func setUp() async throws {
        try await Emulator.requireRunning()
        try XCTSkipUnless(FirebaseSetup.usesEmulator, "This build signs in to the real project, not the emulator.")
        backend = FirebaseAuthBackend(auth: FirebaseSetup.configure())
        try? backend.signOut()
    }

    override func tearDown() async throws {
        try? backend?.signOut()
    }

    func testANewAccountIsSignedInWithItsName() async throws {
        let email = Emulator.newEmail()

        let account = try await backend.createAccount(displayName: "Ana", email: email, password: password)

        XCTAssertEqual(account.email, email)
        XCTAssertEqual(account.displayName, "Ana")
        XCTAssertEqual(backend.currentAccount?.id, account.id)
    }

    func testAWrongPasswordNeverSignsIn() async throws {
        let email = Emulator.newEmail()
        _ = try await backend.createAccount(displayName: "Ana", email: email, password: password)
        try backend.signOut()

        await XCTAssertThrowsFailure(.wrongEmailOrPassword) {
            _ = try await self.backend.signIn(email: email, password: "guitar124")
        }
        XCTAssertNil(backend.currentAccount)
    }

    func testAnUnknownEmailGetsTheSameAnswerAsAWrongPassword() async {
        await XCTAssertThrowsFailure(.wrongEmailOrPassword) {
            _ = try await self.backend.signIn(email: Emulator.newEmail(), password: self.password)
        }
    }

    func testSigningOutAndBackInIsTheSameAccount() async throws {
        let email = Emulator.newEmail()
        let created = try await backend.createAccount(displayName: "Ana", email: email, password: password)
        try backend.signOut()
        XCTAssertNil(backend.currentAccount)

        let again = try await backend.signIn(email: email, password: password)

        XCTAssertEqual(again.id, created.id)
        XCTAssertEqual(again.displayName, "Ana")
    }

    func testAnEmailCanHaveOnlyOneAccount() async throws {
        let email = Emulator.newEmail()
        _ = try await backend.createAccount(displayName: "Ana", email: email, password: password)
        try backend.signOut()

        await XCTAssertThrowsFailure(.emailInUse) {
            _ = try await self.backend.createAccount(displayName: "Bo", email: email, password: self.password)
        }
    }

    // MARK: - Google (P2-03). The emulator takes a stand-in Google account instead of Google's real sheet.

    private func googleBackend(email: String, cancels: Bool = false) -> FirebaseAuthBackend {
        let picker = EmulatorGoogleAccountPicker(arguments: [])
        picker.email = email
        picker.cancels = cancels
        return FirebaseAuthBackend(auth: FirebaseSetup.configure(), google: picker)
    }

    func testGoogleCreatesAnAccountAndSignsBackInAsTheSameOne() async throws {
        let email = Emulator.newEmail()
        let google = googleBackend(email: email)

        let first = try await google.signInWithGoogle()
        XCTAssertEqual(first?.email, email)
        XCTAssertEqual(first?.displayName, "Google Player")
        try google.signOut()
        XCTAssertNil(google.currentAccount)

        let again = try await google.signInWithGoogle()
        XCTAssertEqual(again?.id, first?.id)
    }

    func testClosingGooglesSheetSignsNobodyIn() async throws {
        let google = googleBackend(email: Emulator.newEmail(), cancels: true)

        let account = try await google.signInWithGoogle()

        XCTAssertNil(account)
        XCTAssertNil(google.currentAccount)
    }

    func testGoogleWithTheEmailOfAnExistingAccountReachesThatAccount() async throws {
        let email = Emulator.newEmail()
        let created = try await backend.createAccount(displayName: "Ana", email: email, password: password)
        try backend.signOut()

        let viaGoogle = try await googleBackend(email: email).signInWithGoogle()

        XCTAssertEqual(viaGoogle?.id, created.id)
    }

    /// The reset email arrives (the emulator keeps it instead of sending it), its link sets a new password, and only
    /// the new password signs in.
    func testAResetEmailSetsANewPassword() async throws {
        let email = Emulator.newEmail()
        let created = try await backend.createAccount(displayName: "Ana", email: email, password: password)
        try backend.signOut()

        try await backend.sendPasswordReset(email: email)
        let code = try await Emulator.resetCode(for: email)
        try await Emulator.setPassword("newGuitar456", code: code)

        await XCTAssertThrowsFailure(.wrongEmailOrPassword) {
            _ = try await self.backend.signIn(email: email, password: self.password)
        }
        let account = try await backend.signIn(email: email, password: "newGuitar456")
        XCTAssertEqual(account.id, created.id)
    }

    func testAResetForAnUnknownEmailLooksTheSame() async throws {
        try await backend.sendPasswordReset(email: Emulator.newEmail())
    }
}

/// The Auth emulator's own endpoints, for what a test would otherwise do in a mailbox.
enum Emulator {
    static let base = URL(string: "http://\(FirebaseSetup.emulatorHost):\(FirebaseSetup.emulatorPort)")!

    static func newEmail() -> String { "player-\(UUID().uuidString.prefix(8).lowercased())@example.com" }

    static func requireRunning() async throws {
        try await requireRunning(port: FirebaseSetup.emulatorPort)
    }

    /// Ports that have answered once in this test run.
    @MainActor private static var answered: Set<Int> = []

    /// Skips the test when no emulator answers on `port`, or fails it when CI requires the emulators. A busy CI runner
    /// can leave the simulator's first requests unanswered for a while, so it asks up to three times, 15 s each.
    @MainActor static func requireRunning(port: Int) async throws {
        if answered.contains(port) { return }
        var request = URLRequest(url: URL(string: "http://\(FirebaseSetup.emulatorHost):\(port)")!)
        request.timeoutInterval = 15
        for _ in 0..<3 {
            if (try? await URLSession.shared.data(for: request)) != nil {
                answered.insert(port)
                return
            }
        }
        if ProcessInfo.processInfo.environment["AMPHION_REQUIRE_AUTH_EMULATOR"] != nil {
            XCTFail("No emulator is running on port \(port).")
        }
        throw XCTSkip("No emulator is running on port \(port).")
    }

    /// The code in the newest reset email sent to this address.
    static func resetCode(for email: String) async throws -> String {
        struct Codes: Decodable {
            struct Code: Decodable { let email: String; let requestType: String; let oobCode: String }
            let oobCodes: [Code]
        }
        let url = base.appending(path: "emulator/v1/projects/\(FirebaseSetup.emulatorProjectID)/oobCodes")
        let (data, _) = try await URLSession.shared.data(from: url)
        let codes = try JSONDecoder().decode(Codes.self, from: data).oobCodes
        let code = codes.last { $0.email == email && $0.requestType == "PASSWORD_RESET" }
        return try XCTUnwrap(code?.oobCode, "No reset email was sent to \(email).")
    }

    /// What the reset link's page does when the user types a new password.
    static func setPassword(_ newPassword: String, code: String) async throws {
        var request = URLRequest(
            url: base.appending(path: "identitytoolkit.googleapis.com/v1/accounts:resetPassword")
                .appending(queryItems: [URLQueryItem(name: "key", value: "emulator-only")]))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["oobCode": code, "newPassword": newPassword])
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        XCTAssertEqual(status, 200, String(decoding: data, as: UTF8.self))
    }
}
