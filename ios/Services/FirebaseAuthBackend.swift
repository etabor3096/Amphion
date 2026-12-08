import FirebaseAuth
import Foundation

/// Email and password sign-in through Firebase Auth (US-01, RC-01). Firebase keeps the password; the app never stores it
/// (DD-10).
@MainActor
final class FirebaseAuthBackend: AuthBackend {
    private let auth: Auth

    init(auth: Auth) {
        self.auth = auth
    }

    var currentAccount: Account? { auth.currentUser.map(Self.account) }

    func signIn(email: String, password: String) async throws(AuthFailure) -> Account {
        do {
            return Self.account(try await auth.signIn(withEmail: email, password: password).user)
        } catch {
            throw Self.failure(error)
        }
    }

    func createAccount(displayName: String, email: String, password: String) async throws(AuthFailure) -> Account {
        let user: User
        do {
            user = try await auth.createUser(withEmail: email, password: password).user
        } catch {
            throw Self.failure(error)
        }
        // The account exists now. A name that fails to save is not worth failing sign-up over; it can be set later in
        // Account (P7-06).
        let change = user.createProfileChangeRequest()
        change.displayName = displayName
        try? await change.commitChanges()
        return Account(id: user.uid, email: user.email, displayName: displayName)
    }

    func sendPasswordReset(email: String) async throws(AuthFailure) {
        do {
            try await auth.sendPasswordReset(withEmail: email)
        } catch {
            let failure = Self.failure(error)
            // An email with no account looks the same as one with an account, so nobody can use this to find out who
            // has one. The real project already answers this way; the emulator does not.
            if failure == .wrongEmailOrPassword { return }
            throw failure
        }
    }

    func signOut() throws(AuthFailure) {
        do {
            try auth.signOut()
        } catch {
            throw Self.failure(error)
        }
    }

    private static func account(_ user: User) -> Account {
        Account(id: user.uid, email: user.email, displayName: user.displayName)
    }

    static func failure(_ error: Error) -> AuthFailure {
        let nsError = error as NSError
        guard nsError.domain == AuthErrorDomain, let code = AuthErrorCode(rawValue: nsError.code) else { return .other }
        switch code {
        // Firebase answers "invalid credential" for both an unknown email and a wrong password, so neither one tells
        // a stranger which emails have accounts.
        case .wrongPassword, .userNotFound, .invalidCredential, .userDisabled: return .wrongEmailOrPassword
        case .emailAlreadyInUse: return .emailInUse
        case .invalidEmail, .missingEmail: return .invalidEmail
        case .weakPassword: return .weakPassword
        case .tooManyRequests: return .tooManyAttempts
        case .networkError: return .offline
        default: return .other
        }
    }
}
