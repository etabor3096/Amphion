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

    func testTheLastAccountIsRestoredAtLaunch() {
        let backend = RecordingBackend()
        backend.currentAccount = Account(id: "u1", email: "ana@example.com", displayName: "Ana")

        XCTAssertEqual(AuthSession(backend: backend).account?.id, "u1")
    }
}

@MainActor
private final class RecordingBackend: AuthBackend {
    var currentAccount: Account?
    var signInFailure: AuthFailure?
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

    func signOut() throws(AuthFailure) {
        currentAccount = nil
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
