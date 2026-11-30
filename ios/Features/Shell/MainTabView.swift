import SwiftUI

/// The app shell. It uses the standard tab bar, which insets scrolling content so the bar doesn't cover the end of it
/// (SDD 6.3). At the largest text size on iOS 27.2, the tab labels did not grow (nor did the Appearance control's).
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
