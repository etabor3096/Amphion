import FirebaseAuth
import FirebaseCore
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

/// Starts Firebase once, when the app launches.
enum FirebaseSetup {
    /// The project the local Auth emulator serves. A `demo-` project never reaches a real Firebase project.
    static let emulatorProjectID = "demo-amphion"
    static let emulatorPort = 9099
    /// The emulator listens on IPv4 only, so this avoids trying `localhost`'s IPv6 address first.
    static let emulatorHost = "127.0.0.1"

    /// True when sign-in goes to the Auth emulator on this Mac instead of the real project.
    static var usesEmulator: Bool {
        #if DEBUG
        // `GoogleService-Info.plist` is kept out of git (RC-06, OD-03), so a debug build without it, such as in CI,
        // uses the emulator.
        ProcessInfo.processInfo.arguments.contains("-use-auth-emulator")
            || Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") == nil
        #else
        false
        #endif
    }

    @MainActor private static var configured: Auth?

    /// Firebase Auth, set up on first use: the real project from `GoogleService-Info.plist`, or the emulator.
    @MainActor
    static func configure() -> Auth {
        if let configured { return configured }
        if FirebaseApp.app() == nil {
            if usesEmulator {
                // Placeholder client settings: the emulator checks none of them.
                let options = FirebaseOptions(googleAppID: "1:000000000000:ios:0000000000000000", gcmSenderID: "000000000000")
                options.apiKey = "emulator-only"
                options.projectID = emulatorProjectID
                FirebaseApp.configure(options: options)
            } else {
                FirebaseApp.configure()
            }
        }
        let auth = Auth.auth()
        if usesEmulator { auth.useEmulator(withHost: emulatorHost, port: emulatorPort) }
        configured = auth
        return auth
    }
}
