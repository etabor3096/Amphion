import Foundation
import Observation

/// The password rules, the same as the demo's Create account and Change password (US-01).
enum PasswordRules {
    static let minimumLength = 8

    static func isLongEnough(_ password: String) -> Bool { password.count >= minimumLength }
    static func hasNumber(_ password: String) -> Bool { password.contains(where: \.isNumber) }
    static func accepts(_ password: String) -> Bool { isLongEnough(password) && hasNumber(password) }
}

/// Whether someone is signed in. Every screen but sign-in waits on this (RC-01).
@MainActor
@Observable
final class AuthSession {
    private(set) var account: Account?
    /// True while a request is out, so buttons can't be pressed twice.
    private(set) var isWorking = false

    @ObservationIgnored private let backend: AuthBackend

    init(backend: AuthBackend) {
        self.backend = backend
        account = backend.currentAccount
    }

    var isSignedIn: Bool { account != nil }

    func signIn(email: String, password: String) async throws(AuthFailure) {
        try await work { () throws(AuthFailure) in
            account = try await backend.signIn(email: Self.trimmed(email), password: password)
        }
    }

    func createAccount(displayName: String, email: String, password: String) async throws(AuthFailure) {
        // The button is off until the rules pass; this keeps a weak password from ever reaching the provider.
        guard PasswordRules.accepts(password) else { throw .weakPassword }
        try await work { () throws(AuthFailure) in
            account = try await backend.createAccount(
                displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
                email: Self.trimmed(email), password: password)
        }
    }

    func sendPasswordReset(email: String) async throws(AuthFailure) {
        try await work { () throws(AuthFailure) in
            try await backend.sendPasswordReset(email: Self.trimmed(email))
        }
    }

    /// Closing Google's sheet leaves the person on sign-in with no error (P2-03).
    func signInWithGoogle() async throws(AuthFailure) {
        try await work { () throws(AuthFailure) in
            if let signedIn = try await backend.signInWithGoogle() { account = signedIn }
        }
    }

    func signOut() throws(AuthFailure) {
        try backend.signOut()
        account = nil
    }

    private func work(_ request: () async throws(AuthFailure) -> Void) async throws(AuthFailure) {
        isWorking = true
        defer { isWorking = false }
        try await request()
    }

    private static func trimmed(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
