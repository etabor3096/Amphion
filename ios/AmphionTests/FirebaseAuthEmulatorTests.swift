import XCTest
import FirebaseFirestore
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

    func testAnEmailAccountAndAGoogleAccountSayHowTheySignIn() async throws {
        let created = try await backend.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: password)
        XCTAssertEqual(created.signInMethod, .email)
        XCTAssertEqual(backend.currentAccount?.signInMethod, .email)
        try backend.signOut()

        let google = googleBackend(email: Emulator.newEmail())
        let viaGoogle = try await google.signInWithGoogle()
        XCTAssertEqual(viaGoogle?.signInMethod, .google)
        try google.signOut()
    }

    /// The name is kept by Auth, so signing in again, as a relaunch does, brings it back (P7-06). It is also stored in
    /// `users/{uid}` (firebase/SCHEMA.md).
    func testANewDisplayNameIsKeptByAuth() async throws {
        let email = Emulator.newEmail()
        _ = try await backend.createAccount(displayName: "Ana", email: email, password: password)

        let renamed = try await backend.updateDisplayName("Ana B")
        XCTAssertEqual(renamed.displayName, "Ana B")
        try await Emulator.requireRunning(port: FirebaseSetup.firestorePort)
        let profile = try await serverRead(FirebaseSetup.firestore().collection("users").document(renamed.id))
        XCTAssertEqual(profile.get("displayName") as? String, "Ana B", "users/{uid} holds the name too")
        try backend.signOut()

        let again = try await backend.signIn(email: email, password: password)
        XCTAssertEqual(again.displayName, "Ana B")
    }

    /// Reads a document from the server, trying for about 30 s. A busy CI runner's emulator has answered UNAVAILABLE
    /// for longer than the old 3 tries over 4 s (twice on 2026-12-12), and after UNAVAILABLE the client waits before
    /// reconnecting, so the waits grow.
    private func serverRead(_ document: DocumentReference) async throws -> DocumentSnapshot {
        for wait in [1, 2, 3, 4, 5, 6, 8] {
            if let snapshot = try? await document.getDocument(source: .server) { return snapshot }
            try await Task.sleep(for: .seconds(wait))
        }
        return try await document.getDocument(source: .server)
    }

    func testChangingThePasswordNeedsTheCurrentOne() async throws {
        let email = Emulator.newEmail()
        _ = try await backend.createAccount(displayName: "Ana", email: email, password: password)

        await XCTAssertThrowsFailure(.wrongCurrentPassword) {
            try await self.backend.changePassword(current: "guitar124", new: "newGuitar456")
        }
        try await backend.changePassword(current: password, new: "newGuitar456")
        try backend.signOut()

        await XCTAssertThrowsFailure(.wrongEmailOrPassword) {
            _ = try await self.backend.signIn(email: email, password: self.password)
        }
        _ = try await backend.signIn(email: email, password: "newGuitar456")
    }

    /// A new email needs the current password, and changes only when the link sent to it is opened.
    func testChangingTheEmailNeedsTheCurrentPasswordAndTheLink() async throws {
        let email = Emulator.newEmail()
        let newEmail = Emulator.newEmail()
        let created = try await backend.createAccount(displayName: "Ana", email: email, password: password)

        await XCTAssertThrowsFailure(.wrongCurrentPassword) {
            try await self.backend.changeEmail(to: newEmail, current: "guitar124")
        }
        try await backend.changeEmail(to: newEmail, current: password)
        XCTAssertEqual(backend.currentAccount?.email, email, "nothing changes before the link is opened")

        let code = try await Emulator.code(for: email, type: "VERIFY_AND_CHANGE_EMAIL")
        try await Emulator.post("accounts:update", ["oobCode": code])
        try? backend.signOut()

        let again = try await backend.signIn(email: newEmail, password: password)
        XCTAssertEqual(again.id, created.id)
        await XCTAssertThrowsFailure(.wrongEmailOrPassword) {
            _ = try await self.backend.signIn(email: email, password: self.password)
        }
    }

    func testANewEmailThatAnotherAccountUsesIsRefused() async throws {
        let taken = Emulator.newEmail()
        _ = try await backend.createAccount(displayName: "Bo", email: taken, password: password)
        try backend.signOut()
        _ = try await backend.createAccount(displayName: "Ana", email: Emulator.newEmail(), password: password)

        await XCTAssertThrowsFailure(.newEmailInUse) {
            try await self.backend.changeEmail(to: taken, current: self.password)
        }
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
        try await code(for: email, type: "PASSWORD_RESET")
    }

    /// The code in the newest email of this kind sent about this account.
    static func code(for email: String, type: String) async throws -> String {
        struct Codes: Decodable {
            struct Code: Decodable { let email: String; let requestType: String; let oobCode: String }
            let oobCodes: [Code]
        }
        let url = base.appending(path: "emulator/v1/projects/\(FirebaseSetup.emulatorProjectID)/oobCodes")
        let (data, _) = try await URLSession.shared.data(from: url)
        let codes = try JSONDecoder().decode(Codes.self, from: data).oobCodes
        let code = codes.last { $0.email == email && $0.requestType == type }
        return try XCTUnwrap(code?.oobCode, "No \(type) email was sent about \(email).")
    }

    /// What the reset link's page does when the user types a new password.
    static func setPassword(_ newPassword: String, code: String) async throws {
        try await post("accounts:resetPassword", ["oobCode": code, "newPassword": newPassword])
    }

    /// What an emailed link's page does: one Auth REST call.
    static func post(_ method: String, _ body: [String: String]) async throws {
        var request = URLRequest(
            url: base.appending(path: "identitytoolkit.googleapis.com/v1/\(method)")
                .appending(queryItems: [URLQueryItem(name: "key", value: "emulator-only")]))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        XCTAssertEqual(status, 200, String(decoding: data, as: UTF8.self))
    }
}
