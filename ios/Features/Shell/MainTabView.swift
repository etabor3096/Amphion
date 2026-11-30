import SwiftUI

/// The app shell. The standard tab bar keeps scrolling content clear of the bar (SDD 6.3) and works with VoiceOver and
/// large text without extra code.
struct MainTabView: View {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @State private var selection = AppTab.library

    var body: some View {
        TabView(selection: $selection) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                screen(for: tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
                    .toolbarBackground(ColorToken.surface.color, for: .tabBar)
            }
        }
        .tint(ColorToken.primary.color)
        .onChange(of: appearance, initial: true) { _, newValue in
            newValue.apply()
        }
    }

    @ViewBuilder
    private func screen(for tab: AppTab) -> some View {
        switch tab {
        case .library: LibraryScreen()
        case .addSong: AddSongScreen()
        case .settings: SettingsScreen()
        }
    }
}

#Preview {
    MainTabView()
}
