import Foundation

/// How someone signs in. Apple and Google keep their own email and password; only email accounts have an Amphion
/// password (DD-10).
enum SignInMethod: Equatable, Sendable {
    case email, google, apple

    /// The provider that manages the email, or nil when the person manages it in Amphion.
    var provider: String? {
        switch self {
        case .email: nil
        case .google: "Google"
        case .apple: "Apple"
        }
    }
}

/// The signed-in person, as the sign-in provider knows them.
struct Account: Equatable, Sendable {
    let id: String
    let email: String?
    let displayName: String?
    var signInMethod: SignInMethod = .email
}

/// Why a sign-in request failed, in words a beginner can act on.
enum AuthFailure: Error, Equatable {
    case wrongEmailOrPassword
    /// Account changes ask for the current password again (US-15).
    case wrongCurrentPassword
    case emailInUse
    /// Change email: the new address already belongs to another account.
    case newEmailInUse
    case invalidEmail
    case weakPassword
    case tooManyAttempts
    case offline
    case other

    var message: String {
        switch self {
        case .wrongEmailOrPassword: String(localized: "That email and password don't match an account. Check them and try again.")
        case .wrongCurrentPassword: String(localized: "That isn't your current password. Check it and try again.")
        case .emailInUse: String(localized: "An account with this email already exists. Sign in instead.")
        case .newEmailInUse: String(localized: "Another account already uses this email.")
        case .invalidEmail: String(localized: "That doesn't look like an email address.")
        case .weakPassword: String(localized: "Choose a longer password: at least 8 characters, with a number.")
        case .tooManyAttempts: String(localized: "Too many tries. Wait a few minutes, then try again.")
        case .offline: String(localized: "Can't reach Amphion. Check your connection and try again.")
        case .other: String(localized: "Something went wrong. Try again.")
        }
    }
}

/// Who the user is (RC-01, DD-10). The app talks to Firebase Auth only through this, so tests can stand in for it.
@MainActor
protocol AuthBackend: AnyObject {
    /// The account that is signed in now, restored from the last run.
    var currentAccount: Account? { get }
    func signIn(email: String, password: String) async throws(AuthFailure) -> Account
    func createAccount(displayName: String, email: String, password: String) async throws(AuthFailure) -> Account
    /// Sends the provider's reset email. The link opens the provider's page to choose a new password.
    func sendPasswordReset(email: String) async throws(AuthFailure)
    /// Google's own sign-in sheet, then the matching Amphion account, created the first time (P2-03, DD-10). Nil when the
    /// person closes the sheet: that is not an error.
    func signInWithGoogle() async throws(AuthFailure) -> Account?
    func signOut() throws(AuthFailure)
    /// The name used in greetings only (DD-09). It is kept by the provider, so it is there after a relaunch.
    func updateDisplayName(_ name: String) async throws(AuthFailure) -> Account
    /// Email accounts only. Checks the current password first (US-15).
    func changePassword(current: String, new: String) async throws(AuthFailure)
    /// Email accounts only. Checks the current password, then emails a link to the new address. The email changes
    /// only when that link is opened, and the provider then asks the person to sign in again with it (US-15).
    func changeEmail(to newEmail: String, current: String) async throws(AuthFailure)
}

/// What Google's sign-in hands back: only the two tokens Firebase Auth needs. No Google password ever reaches the app.
struct GoogleTokens: Sendable, Equatable {
    let idToken: String
    let accessToken: String
}

/// Google's step of Google sign-in: shows Google's sheet and returns its tokens, or nil when it is closed.
@MainActor
protocol GoogleAccountPicker: AnyObject {
    func pick() async throws(AuthFailure) -> GoogleTokens?
}
