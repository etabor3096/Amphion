import SwiftUI

@main
struct AmphionApp: App {
    @State private var session: AuthSession

    init() {
        AmphionFont.registerAll()
        _session = State(initialValue: AuthSession(backend: Self.makeAuthBackend()))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
        }
    }

    @MainActor
    private static func makeAuthBackend() -> AuthBackend {
        #if DEBUG
        if StandInAuthBackend.isRequested { return StandInAuthBackend() }
        #endif
        return FirebaseAuthBackend(auth: FirebaseSetup.configure())
    }
}

/// Signed-out users see only sign-in; signed-in users land on the Library (RC-01).
struct RootView: View {
    @Environment(AuthSession.self) private var session
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system

    var body: some View {
        Group {
            if session.isSignedIn {
                MainTabView()
                    // A new MainTabView, on the Library tab, for every account.
                    .id(session.account?.id)
            } else {
                SignInScreen()
            }
        }
        .onChange(of: appearance, initial: true) { _, newValue in
            newValue.apply()
        }
    }
}
