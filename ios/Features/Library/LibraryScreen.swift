import SwiftUI

/// The user's songs. The real list, with live Processing, Ready and Failed states, comes with the cloud work (P7-01);
/// until then Debug builds list the sample song.
struct LibraryScreen: View {
    private let songs: [ReadySong]

    init() {
        #if DEBUG
            songs = SampleSong.load().map { [$0] } ?? []
        #else
            songs = []
        #endif
    }

    var body: some View {
        NavigationStack {
            TabScreen(tab: .library) {
                VStack(spacing: 12) {
                    ForEach(songs, id: \.song.id) { ready in
                        NavigationLink(value: ready) {
                            SongCard(song: ready.song)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("song-\(ready.song.id)")
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ReadySong.self) { ready in
                SongScreen(song: ready.song, data: ready.data)
            }
        }
    }
}

private struct SongCard: View {
    let song: Song

    var body: some View {
        HStack(spacing: 14) {
            SongArtwork(size: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title).amphionType(.bodyLarge)
                if let artist = song.artist {
                    Text(artist).amphionType(.caption).foregroundStyle(ColorToken.muted.color)
                }
                Text("\(song.status.title) · \(SongLength.text(song.duration))")
                    .amphionType(.caption)
                    .foregroundStyle(ColorToken.muted.color)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .foregroundStyle(ColorToken.muted.color)
                .accessibilityHidden(true)
        }
        .padding(14)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ColorToken.border.color))
        .contentShape(Rectangle())
    }
}
