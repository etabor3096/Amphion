import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseStorage
import Foundation

/// Starts Firebase once, when the app launches: the real project from `GoogleService-Info.plist`, or the local emulators.
enum FirebaseSetup {
    /// The project the local emulators serve. A `demo-` project never reaches a real Firebase project.
    static let emulatorProjectID = "demo-amphion"
    static let emulatorBucket = "demo-amphion.appspot.com"
    /// The emulators listen on IPv4 only, so this avoids trying `localhost`'s IPv6 address first.
    static let emulatorHost = "127.0.0.1"
    /// The Auth emulator's port; the others are below. All match `firebase/firebase.json`.
    static let emulatorPort = 9099
    static let firestorePort = 8080
    static let storagePort = 9199

    /// True when the app talks to the emulators on this Mac instead of the real project.
    static var usesEmulator: Bool {
        #if DEBUG
        // `GoogleService-Info.plist` is kept out of git (RC-06, OD-03), so a debug build without it, such as in CI,
        // uses the emulators.
        ProcessInfo.processInfo.arguments.contains("-use-auth-emulator")
            || Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") == nil
        #else
        false
        #endif
    }

    @MainActor private static var isConfigured = false

    @MainActor
    private static func start() {
        guard !isConfigured else { return }
        isConfigured = true
        if FirebaseApp.app() == nil {
            if usesEmulator {
                // Placeholder client settings: the emulators check none of them.
                let options = FirebaseOptions(
                    googleAppID: "1:000000000000:ios:0000000000000000", gcmSenderID: "000000000000")
                options.apiKey = "emulator-only"
                options.projectID = emulatorProjectID
                options.storageBucket = emulatorBucket
                FirebaseApp.configure(options: options)
            } else {
                FirebaseApp.configure()
            }
        }
        let storage = Storage.storage()
        // An upload that can't reach the server gives up after this long and offers Retry, instead of trying for ten
        // minutes (P3-05).
        storage.maxUploadRetryTime = 20
        if usesEmulator {
            Auth.auth().useEmulator(withHost: emulatorHost, port: emulatorPort)
            let settings = Firestore.firestore().settings
            settings.host = "\(emulatorHost):\(firestorePort)"
            settings.isSSLEnabled = false
            Firestore.firestore().settings = settings
            storage.useEmulator(withHost: emulatorHost, port: storagePort)
        }
    }

    /// Google's sign-in sheet for the real project. The Auth emulator can't use Google's real sheet, so with the emulators
    /// a stand-in Google account signs in instead (debug builds only).
    @MainActor
    static func googleAccountPicker() -> GoogleAccountPicker {
        #if DEBUG
        if usesEmulator { return EmulatorGoogleAccountPicker() }
        #endif
        return GoogleSignInPicker()
    }

    /// Firebase Auth, set up on first use.
    @MainActor
    static func configure() -> Auth {
        start()
        return Auth.auth()
    }

    @MainActor
    static func firestore() -> Firestore {
        start()
        return Firestore.firestore()
    }

    @MainActor
    static func storage() -> Storage {
        start()
        return Storage.storage()
    }
}
