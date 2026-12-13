import SwiftUI

/// The app shell. It uses the standard tab bar, which insets scrolling content so the bar doesn't cover the end of it
/// (SDD 6.3). At the largest text size on iOS 27.2, the tab labels did not grow (nor did the Appearance control's).
struct MainTabView: View {
    @State private var selection = AppTab.library
    @State private var songs: SongsModel

    init(songs: SongsModel) {
        _songs = State(initialValue: songs)
    }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                screen(for: tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
                    .toolbarBackground(ColorToken.surface.color, for: .tabBar)
            }
        }
        .tint(ReadableColor.primary.color)
        .environment(songs)
        .onAppear { songs.start() }
        .onDisappear { songs.stop() }
    }

    @ViewBuilder
    private func screen(for tab: AppTab) -> some View {
        switch tab {
        case .library: LibraryScreen(onAddSong: { selection = .addSong })
        case .addSong: AddSongScreen(onSubmitted: { selection = .library })
        case .settings: SettingsScreen()
        }
    }
}

#if DEBUG
#Preview {
    MainTabView(songs: SongsModel(owner: "preview", cloud: StandInSongCloud()))
}
#endif
