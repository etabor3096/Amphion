import SwiftUI

/// The top of the Song screen: the song's artwork, its title and artist, and Change Photo (US-18, demo
/// `07-song-screen`). It follows the live song in the Library, so a new picture or name shows here at once. The demo's
/// full-width artwork would push the first row of the tab below the practice bar, so the artwork sits beside the title.
struct SongHeader: View {
    let song: Song
    /// Absent only in previews.
    @Environment(SongsModel.self) private var songs: SongsModel?

    @Environment(\.dynamicTypeSize) private var typeSize

    private var live: Song { songs?.songs.first { $0.id == song.id } ?? song }

    var body: some View {
        // The artwork above the title at the accessibility text sizes, so the title keeps the screen's width.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            SongArtwork(song: live, size: 104)
                .shadow(color: .black.opacity(0.16), radius: 10, y: 6)
            VStack(alignment: .leading, spacing: 4) {
                Text(live.title)
                    .amphionType(.heading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("song-title")
                if let artist = live.artist {
                    Text(artist)
                        .amphionType(.bodyLarge)
                        .foregroundStyle(ColorToken.muted.color)
                }
                if songs != nil {
                    ChangePhotoButton(song: live)
                        .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
