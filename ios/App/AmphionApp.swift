import SwiftUI

@main
struct AmphionApp: App {
    @State private var session: AuthSession

    init() {
        AmphionFont.registerAll()
        #if DEBUG
        // For UI tests of a first look: the "?" explainer shows again.
        if ProcessInfo.processInfo.arguments.contains("-uitest-reset-explainer") {
            UserDefaults.standard.removeObject(forKey: UnsureExplainer.storageKey)
        }
        #endif
        _session = State(initialValue: AuthSession(backend: Self.makeAuthBackend()))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                // Google sign-in can come back to the app through its URL scheme (P2-03).
                .onOpenURL { url in _ = GoogleSignInPicker.handle(url) }
        }
    }

    @MainActor
    private static func makeAuthBackend() -> AuthBackend {
        #if DEBUG
        if StandInAuthBackend.isRequested { return StandInAuthBackend() }
        #endif
        return FirebaseAuthBackend(auth: FirebaseSetup.configure())
    }

    /// Where songs are stored: the stand-in for UI tests that use the stand-in account, otherwise Firebase.
    @MainActor
    static func makeSongCloud() -> SongCloud {
        #if DEBUG
        if StandInAuthBackend.isRequested { return StandInSongCloud() }
        #endif
        return FirebaseSongCloud(firestore: FirebaseSetup.firestore(), storage: FirebaseSetup.storage())
    }
}

/// Signed-out users see only sign-in; signed-in users land on the Library (RC-01).
struct RootView: View {
    @Environment(AuthSession.self) private var session
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system

    var body: some View {
        Group {
            if let account = session.account {
                // A new MainTabView, on the Library tab, for every account.
                MainTabView(songs: SongsModel(owner: account.id, cloud: AmphionApp.makeSongCloud()))
                    .id(account.id)
            } else {
                SignInScreen()
            }
        }
        .onChange(of: appearance, initial: true) { _, newValue in
            newValue.apply()
        }
    }
}

// Broken on purpose to show ios-tests blocks the merge (#43).
let redDemo: Int = "not a number"
