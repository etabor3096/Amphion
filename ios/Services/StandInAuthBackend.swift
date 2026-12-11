#if DEBUG
import Foundation

/// A signed-in stand-in account for UI tests of the screens behind sign-in, so they don't need the Auth emulator.
/// Only in debug builds, and only with the `-uitest-signed-in` launch argument.
@MainActor
final class StandInAuthBackend: AuthBackend {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-uitest-signed-in") }

    private(set) var currentAccount: Account? = Account(id: "stand-in", email: "player@example.com", displayName: "Player")

    func signIn(email: String, password: String) async throws(AuthFailure) -> Account {
        let account = Account(id: "stand-in", email: email, displayName: "Player")
        currentAccount = account
        return account
    }

    func createAccount(displayName: String, email: String, password: String) async throws(AuthFailure) -> Account {
        let account = Account(id: "stand-in", email: email, displayName: displayName)
        currentAccount = account
        return account
    }

    func sendPasswordReset(email: String) async throws(AuthFailure) {}

    func signInWithGoogle() async throws(AuthFailure) -> Account? {
        let account = Account(id: "stand-in", email: "player@gmail.com", displayName: "Player", signInMethod: .google)
        currentAccount = account
        return account
    }

    func signOut() throws(AuthFailure) { currentAccount = nil }

    func updateDisplayName(_ name: String) async throws(AuthFailure) -> Account {
        let account = Account(
            id: currentAccount?.id ?? "stand-in", email: currentAccount?.email, displayName: name,
            signInMethod: currentAccount?.signInMethod ?? .email)
        currentAccount = account
        return account
    }

    func changePassword(current: String, new: String) async throws(AuthFailure) {}

    func changeEmail(to newEmail: String, current: String) async throws(AuthFailure) {}
}
#endif
