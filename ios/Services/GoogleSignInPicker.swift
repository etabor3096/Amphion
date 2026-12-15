import FirebaseCore
import GoogleSignIn
import UIKit

/// Google's own sign-in sheet (Google's GoogleSignIn library, P2-03). It returns the tokens Firebase Auth needs, or nil when
/// the person closes the sheet. The Google password is typed into Google's page, never into Amphion (DD-10).
@MainActor
final class GoogleSignInPicker: GoogleAccountPicker {
    func pick() async throws(AuthFailure) -> GoogleTokens? {
        // The client ID comes from GoogleService-Info.plist, which has it once Google is turned on in the Firebase console.
        guard let clientID = FirebaseApp.app()?.options.clientID, let presenter = Self.topViewController() else {
            throw .other
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        let outcome: Result<GoogleTokens?, AuthFailure> = await withCheckedContinuation { continuation in
            GIDSignIn.sharedInstance.signIn(withPresenting: presenter) { result, error in
                continuation.resume(returning: Self.outcome(result, error))
            }
        }
        return try outcome.get()
    }

    /// Lets Google's library finish a sign-in that comes back to the app through its URL scheme.
    static func handle(_ url: URL) -> Bool {
        GIDSignIn.sharedInstance.handle(url)
    }

    nonisolated private static func outcome(_ result: GIDSignInResult?, _ error: Error?) -> Result<GoogleTokens?, AuthFailure> {
        if let error {
            let nsError = error as NSError
            if nsError.domain == kGIDSignInErrorDomain, nsError.code == GIDSignInError.canceled.rawValue {
                return .success(nil)
            }
            return .failure(nsError.domain == NSURLErrorDomain ? .offline : .other)
        }
        guard let user = result?.user, let idToken = user.idToken?.tokenString else { return .failure(.other) }
        return .success(GoogleTokens(idToken: idToken, accessToken: user.accessToken.tokenString))
    }

    private static func topViewController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
