import XCTest
@testable import Amphion

@MainActor
final class AuthSessionTests: XCTestCase {
    func testThePasswordRulesMatchTheDemo() {
        XCTAssertFalse(PasswordRules.accepts("short1"))
        XCTAssertFalse(PasswordRules.accepts("no numbers here"))
        XCTAssertTrue(PasswordRules.accepts("eight ch4"))
        XCTAssertTrue(PasswordRules.isLongEnough("12345678"))
        XCTAssertFalse(PasswordRules.hasNumber("abcdefgh"))
    }

    func testAPasswordThatBreaksTheRulesNeverReachesTheProvider() async {
        let backend = RecordingBackend()
        let session = AuthSession(backend: backend)

        await XCTAssertThrowsFailure(.weakPassword) {
            try await session.createAccount(displayName: "Ana", email: "ana@example.com", password: "password")
        }
        XCTAssertTrue(backend.requests.isEmpty)
        XCTAssertFalse(session.isSignedIn)
    }

    func testAWrongPasswordLeavesTheUserSignedOut() async {
        let backend = RecordingBackend()
        backend.signInFailure = .wrongEmailOrPassword
        let session = AuthSession(backend: backend)

        await XCTAssertThrowsFailure(.wrongEmailOrPassword) {
            try await session.signIn(email: "ana@example.com", password: "wrong pass 1")
        }
        XCTAssertFalse(session.isSignedIn)
        XCTAssertFalse(session.isWorking)
    }

    func testSpacesAroundTheEmailAndNameAreDropped() async throws {
        let backend = RecordingBackend()
        let session = AuthSession(backend: backend)

        try await session.createAccount(displayName: " Ana ", email: " ana@example.com\n", password: "guitar123")

        XCTAssertEqual(backend.requests, ["create Ana ana@example.com"])
        XCTAssertEqual(session.account?.email, "ana@example.com")
    }

    func testSigningOutForgetsTheAccount() async throws {
        let backend = RecordingBackend()
        let session = AuthSession(backend: backend)
        try await session.signIn(email: "ana@example.com", password: "guitar123")
        XCTAssertTrue(session.isSignedIn)

        try session.signOut()

        XCTAssertFalse(session.isSignedIn)
        XCTAssertNil(backend.currentAccount)
    }

    func testGoogleSignInSignsInWithTheGoogleAccount() async throws {
        let backend = RecordingBackend()
        backend.googleAccount = Account(id: "g1", email: "ana@gmail.com", displayName: "Ana")
        let session = AuthSession(backend: backend)

        try await session.signInWithGoogle()

        XCTAssertEqual(session.account?.id, "g1")
        XCTAssertEqual(backend.requests, ["google"])
        XCTAssertFalse(session.isWorking)
    }

    func testClosingGooglesSheetStaysOnSignInWithoutAnError() async throws {
        let backend = RecordingBackend()
        backend.googleAccount = nil  // the person closed Google's sheet
        let session = AuthSession(backend: backend)

        try await session.signInWithGoogle()

        XCTAssertFalse(session.isSignedIn)
        XCTAssertFalse(session.isWorking)
    }

    func testAGoogleFailureLeavesTheUserSignedOut() async {
        let backend = RecordingBackend()
        backend.googleFailure = .offline
        let session = AuthSession(backend: backend)

        await XCTAssertThrowsFailure(.offline) { try await session.signInWithGoogle() }
        XCTAssertFalse(session.isSignedIn)
        XCTAssertFalse(session.isWorking)
    }

    func testTheLastAccountIsRestoredAtLaunch() {
        let backend = RecordingBackend()
        backend.currentAccount = Account(id: "u1", email: "ana@example.com", displayName: "Ana")

        XCTAssertEqual(AuthSession(backend: backend).account?.id, "u1")
    }

    func testANewDisplayNameIsTrimmedAndABlankOneIsIgnored() async throws {
        let backend = RecordingBackend()
        backend.currentAccount = Account(id: "u1", email: "ana@example.com", displayName: "Ana")
        let session = AuthSession(backend: backend)

        try await session.updateDisplayName("  Ana B  ")
        XCTAssertEqual(session.account?.displayName, "Ana B")
        try await session.updateDisplayName("   ")
        try await session.updateDisplayName("Ana B")
        XCTAssertEqual(backend.requests, ["name Ana B"], "a blank or unchanged name is not sent")
        XCTAssertEqual(session.account?.displayName, "Ana B")
        try await session.updateDisplayName(String(repeating: "a", count: 120))
        XCTAssertEqual(session.account?.displayName?.count, AuthSession.displayNameLimit)

        try session.signOut()
        try await session.updateDisplayName("Bo")
        XCTAssertNil(session.account, "a name saved after sign-out must not sign anyone back in")
        XCTAssertEqual(backend.requests.count, 2)
    }

    func testANewPasswordThatBreaksTheRulesNeverReachesTheProvider() async {
        let backend = RecordingBackend()
        backend.currentAccount = Account(id: "u1", email: "ana@example.com", displayName: "Ana")
        let session = AuthSession(backend: backend)

        await XCTAssertThrowsFailure(.weakPassword) {
            try await session.changePassword(current: "guitar123", new: "short")
        }
        XCTAssertTrue(backend.requests.isEmpty)
        try? await session.changePassword(current: "guitar123", new: "guitar456")
        XCTAssertEqual(backend.requests, ["password guitar123 guitar456"])
    }

    func testChangeEmailSendsTheTrimmedAddressWithTheCurrentPassword() async throws {
        let backend = RecordingBackend()
        backend.currentAccount = Account(id: "u1", email: "ana@example.com", displayName: "Ana")
        let session = AuthSession(backend: backend)

        try await session.changeEmail(to: " ana@new.example.com ", current: "guitar123")
        XCTAssertEqual(backend.requests, ["email ana@new.example.com guitar123"])
        XCTAssertEqual(session.account?.email, "ana@example.com", "the email changes only after the link is opened")
    }
}

@MainActor
private final class RecordingBackend: AuthBackend {
    var currentAccount: Account?
    var signInFailure: AuthFailure?
    var googleAccount: Account?
    var googleFailure: AuthFailure?
    private(set) var requests: [String] = []

    func signIn(email: String, password: String) async throws(AuthFailure) -> Account {
        requests.append("sign in \(email)")
        if let signInFailure { throw signInFailure }
        let account = Account(id: "u1", email: email, displayName: nil)
        currentAccount = account
        return account
    }

    func createAccount(displayName: String, email: String, password: String) async throws(AuthFailure) -> Account {
        requests.append("create \(displayName) \(email)")
        let account = Account(id: "u1", email: email, displayName: displayName)
        currentAccount = account
        return account
    }

    func sendPasswordReset(email: String) async throws(AuthFailure) {
        requests.append("reset \(email)")
    }

    func signInWithGoogle() async throws(AuthFailure) -> Account? {
        requests.append("google")
        if let googleFailure { throw googleFailure }
        currentAccount = googleAccount ?? currentAccount
        return googleAccount
    }

    func signOut() throws(AuthFailure) {
        currentAccount = nil
    }

    func updateDisplayName(_ name: String) async throws(AuthFailure) -> Account {
        requests.append("name \(name)")
        let account = Account(id: "u1", email: currentAccount?.email, displayName: name)
        currentAccount = account
        return account
    }

    func changePassword(current: String, new: String) async throws(AuthFailure) {
        requests.append("password \(current) \(new)")
    }

    func changeEmail(to newEmail: String, current: String) async throws(AuthFailure) {
        requests.append("email \(newEmail) \(current)")
    }
}

@MainActor
func XCTAssertThrowsFailure(
    _ expected: AuthFailure, file: StaticString = #filePath, line: UInt = #line,
    _ body: () async throws -> Void
) async {
    do {
        try await body()
        XCTFail("Expected \(expected), but nothing was thrown", file: file, line: line)
    } catch {
        XCTAssertEqual(error as? AuthFailure, expected, file: file, line: line)
    }
}
