import SwiftUI

/// The top of the Song screen (demo `07-song-screen`): the song's artwork large, its title and artist, and Change Photo
/// (US-18). It follows the live song in the Library, so a new picture or name shows here at once.
struct SongHeader: View {
    let song: Song
    /// Absent only in previews.
    @Environment(SongsModel.self) private var songs: SongsModel?
    private let artworkSide: CGFloat = 200

    private var live: Song { songs?.songs.first { $0.id == song.id } ?? song }

    var body: some View {
        VStack(spacing: 14) {
            SongArtwork(song: live, size: artworkSide)
                .shadow(color: .black.opacity(0.18), radius: 18, y: 10)
            VStack(spacing: 4) {
                Text(live.title)
                    .amphionType(.heading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("song-title")
                if let artist = live.artist {
                    Text(artist)
                        .amphionType(.bodyLarge)
                        .foregroundStyle(ColorToken.muted.color)
                }
            }
            .multilineTextAlignment(.center)
            if songs != nil {
                ChangePhotoButton(song: live)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}
