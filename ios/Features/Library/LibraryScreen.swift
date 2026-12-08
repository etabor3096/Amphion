import SwiftUI

/// The user's songs, newest first, with their live state (US-06). Opening a Ready song's tab from the cloud comes with
/// P7-01; Debug builds also list the sample song, which opens.
struct LibraryScreen: View {
    @Environment(SongsModel.self) private var cloud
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
                    ForEach(cloud.songs) { song in
                        SongCard(song: song, upload: cloud.uploads[song.id], opens: false) {
                            Task { await cloud.retry(song.id) }
                        }
                        // A container, so the card's identifier doesn't replace those of the status and Retry inside.
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("song-\(song.id)")
                    }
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
    var upload: SongsModel.Upload? = nil
    var opens = true
    var onRetry: () -> Void = {}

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
                    .accessibilityIdentifier("song-status")
                uploadState
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if opens {
                Image(systemName: "chevron.right")
                    .foregroundStyle(ColorToken.muted.color)
                    .accessibilityHidden(true)
            }
        }
        .padding(14)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ColorToken.border.color))
        .contentShape(Rectangle())
    }
}

extension SongCard {
    @ViewBuilder
    fileprivate var uploadState: some View {
        switch upload {
        case .sending(let fraction):
            ProgressView(value: fraction) {
                Text("Uploading \(Int((fraction * 100).rounded()))%")
                    .amphionType(.caption)
                    .foregroundStyle(ColorToken.muted.color)
            }
            .tint(ColorToken.primary.color)
            .accessibilityIdentifier("upload-progress")
        case .failed(let failure):
            VStack(alignment: .leading, spacing: 6) {
                Text(failure.message)
                    .amphionType(.caption)
                    .foregroundStyle(ColorToken.error.color)
                    .accessibilityIdentifier("upload-failed")
                Button("Retry upload", action: onRetry)
                    .amphionType(.label)
                    .foregroundStyle(ColorToken.primary.color)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("retry-upload")
            }
        case nil:
            EmptyView()
        }
    }
}

