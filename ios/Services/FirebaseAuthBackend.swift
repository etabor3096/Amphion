import FirebaseAuth
import FirebaseFirestore
import Foundation

/// Email and password, and Google, sign-in through Firebase Auth (US-01, RC-01, P2-03). Firebase keeps the password; the
/// app never stores it, and Google users have no Amphion password at all (DD-10).
@MainActor
final class FirebaseAuthBackend: AuthBackend {
    private let auth: Auth
    private let google: GoogleAccountPicker
    private let firestore: Firestore

    /// `google` defaults to Google's real sheet, or to the emulator stand-in when the app talks to the emulators.
    init(auth: Auth, google: GoogleAccountPicker? = nil, firestore: Firestore? = nil) {
        self.auth = auth
        self.google = google ?? FirebaseSetup.googleAccountPicker()
        self.firestore = firestore ?? FirebaseSetup.firestore()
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
        saveProfile(displayName, uid: user.uid)
        return Account(id: user.uid, email: user.email, displayName: displayName, signInMethod: .email)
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

    func signInWithGoogle() async throws(AuthFailure) -> Account? {
        guard let tokens = try await google.pick() else { return nil }
        let credential = GoogleAuthProvider.credential(withIDToken: tokens.idToken, accessToken: tokens.accessToken)
        do {
            return Self.account(try await auth.signIn(with: credential).user)
        } catch {
            // "Email and password don't match" makes no sense after Google's sheet.
            let failure = Self.failure(error)
            throw failure == .wrongEmailOrPassword ? .other : failure
        }
    }

    func signOut() throws(AuthFailure) {
        do {
            try auth.signOut()
        } catch {
            throw Self.failure(error)
        }
    }

    func updateDisplayName(_ name: String) async throws(AuthFailure) -> Account {
        guard let user = auth.currentUser else { throw .other }
        let change = user.createProfileChangeRequest()
        change.displayName = name
        do {
            try await change.commitChanges()
        } catch {
            throw Self.failure(error)
        }
        saveProfile(name, uid: user.uid)
        return Self.account(user)
    }

    /// The name also goes in `users/{uid}` (firebase/SCHEMA.md). Auth's copy is the one the app shows, so this write is
    /// queued on the phone and not waited for, like the app's other Firestore writes.
    private func saveProfile(_ displayName: String, uid: String) {
        firestore.collection("users").document(uid).setData(["displayName": displayName], merge: true)
    }

    func changePassword(current: String, new: String) async throws(AuthFailure) {
        try await reauthenticate(current: current)
        guard let user = auth.currentUser else { throw .other }
        do {
            try await user.updatePassword(to: new)
        } catch {
            throw Self.failure(error)
        }
    }

    func changeEmail(to newEmail: String, current: String) async throws(AuthFailure) {
        try await reauthenticate(current: current)
        guard let user = auth.currentUser else { throw .other }
        do {
            try await user.sendEmailVerification(beforeUpdatingEmail: newEmail)
        } catch {
            let failure = Self.failure(error)
            throw failure == .emailInUse ? .newEmailInUse : failure
        }
    }

    /// Signs in again with the current password, so a phone left unlocked can't change the account (US-15).
    private func reauthenticate(current: String) async throws(AuthFailure) {
        guard let user = auth.currentUser, let email = user.email else { throw .other }
        do {
            try await user.reauthenticate(with: EmailAuthProvider.credential(withEmail: email, password: current))
        } catch {
            let failure = Self.failure(error)
            throw failure == .wrongEmailOrPassword ? .wrongCurrentPassword : failure
        }
    }

    private static func account(_ user: User) -> Account {
        Account(id: user.uid, email: user.email, displayName: user.displayName, signInMethod: signInMethod(user))
    }

    /// An account with an Amphion password counts as an email account, even if Google or Apple is linked too.
    private static func signInMethod(_ user: User) -> SignInMethod {
        let providers = Set(user.providerData.map(\.providerID))
        if providers.contains(EmailAuthProvider.id) { return .email }
        if providers.contains(GoogleAuthProvider.id) { return .google }
        if providers.contains("apple.com") { return .apple }
        return .email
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
