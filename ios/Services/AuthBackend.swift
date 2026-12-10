import Foundation

/// The signed-in person, as the sign-in provider knows them.
struct Account: Equatable, Sendable {
    let id: String
    let email: String?
    let displayName: String?
}

/// Why a sign-in request failed, in words a beginner can act on.
enum AuthFailure: Error, Equatable {
    case wrongEmailOrPassword
    case emailInUse
    case invalidEmail
    case weakPassword
    case tooManyAttempts
    case offline
    case other

    var message: String {
        switch self {
        case .wrongEmailOrPassword: "That email and password don't match an account. Check them and try again."
        case .emailInUse: "An account with this email already exists. Sign in instead."
        case .invalidEmail: "That doesn't look like an email address."
        case .weakPassword: "Choose a longer password: at least 8 characters, with a number."
        case .tooManyAttempts: "Too many tries. Wait a few minutes, then try again."
        case .offline: "Can't reach Amphion. Check your connection and try again."
        case .other: "Something went wrong. Try again."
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
