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
                displayName: String(displayName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.displayNameLimit)),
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

    /// The longest display name `users/{uid}` accepts (firebase/SCHEMA.md).
    static let displayNameLimit = 100

    /// Saves a new display name. A blank one is refused; the old name stays (DD-09).
    func updateDisplayName(_ name: String) async throws(AuthFailure) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.displayNameLimit))
        guard let current = account, !trimmed.isEmpty, trimmed != current.displayName else { return }
        try await work { () throws(AuthFailure) in
            account = try await backend.updateDisplayName(trimmed)
        }
    }

    func changePassword(current: String, new: String) async throws(AuthFailure) {
        guard PasswordRules.accepts(new) else { throw .weakPassword }
        try await work { () throws(AuthFailure) in
            try await backend.changePassword(current: current, new: new)
        }
    }

    func changeEmail(to newEmail: String, current: String) async throws(AuthFailure) {
        try await work { () throws(AuthFailure) in
            try await backend.changeEmail(to: Self.trimmed(newEmail), current: current)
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
