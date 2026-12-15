#if DEBUG
import Foundation

/// Google sign-in against the Firebase Auth emulator, which can't show Google's real sheet (P2-03). It hands the emulator
/// a stand-in Google ID token: unsigned JSON, which only the emulator accepts. Debug builds with the emulators only.
///
/// Launch arguments for UI tests: `-uitest-google-email <email>` picks the Google account, and `-uitest-google-cancels`
/// acts as if the person closed Google's sheet.
@MainActor
final class EmulatorGoogleAccountPicker: GoogleAccountPicker {
    var email: String
    var name: String
    var cancels: Bool

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        email = Self.value(after: "-uitest-google-email", in: arguments) ?? "google.player@example.com"
        name = "Google Player"
        cancels = arguments.contains("-uitest-google-cancels")
    }

    func pick() async throws(AuthFailure) -> GoogleTokens? {
        guard !cancels else { return nil }
        let claims: [String: Any] = ["sub": "google-\(email)", "email": email, "email_verified": true, "name": name]
        guard let data = try? JSONSerialization.data(withJSONObject: claims, options: .sortedKeys),
              let idToken = String(data: data, encoding: .utf8)
        else { throw .other }
        return GoogleTokens(idToken: idToken, accessToken: "emulator-access-token")
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}
#endif
