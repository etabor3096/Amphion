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
                        SongCard(
                            song: song, upload: cloud.uploads[song.id], opens: false,
                            hasAudio: !cloud.withoutAudio.contains(song.id),
                            onRetry: {
                                // A song the service failed goes back to Processing first; otherwise only the audio
                                // is sent again.
                                Task {
                                    if song.status == .failed {
                                        await cloud.retryProcessing(song.id)
                                    } else {
                                        await cloud.retry(song.id)
                                    }
                                }
                            },
                            onDelete: { Task { await cloud.delete(song.id) } }
                        )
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
    var hasAudio = true
    var onRetry: () -> Void = {}
    var onDelete: () -> Void = {}
    @State private var confirmingDelete = false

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
                failedState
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

    /// The service couldn't make a tab (US-06, RC-09). Retry sends the copy on this phone again; without it, the song
    /// can only be deleted.
    @ViewBuilder
    fileprivate var failedState: some View {
        if song.status == .failed, upload == nil {
            VStack(alignment: .leading, spacing: 6) {
                Label("Couldn't process this song", systemImage: "exclamationmark.circle")
                    .amphionType(.caption)
                    .foregroundStyle(ColorToken.error.color)
                    .accessibilityIdentifier("processing-failed")
                if hasAudio {
                    Button("Retry", systemImage: "arrow.clockwise", action: onRetry)
                        .amphionType(.label)
                        .foregroundStyle(ColorToken.primary.color)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("retry-processing")
                } else {
                    Text("Its audio isn't on this iPhone anymore, so it can't be tried again.")
                        .amphionType(.caption)
                        .foregroundStyle(ColorToken.muted.color)
                        .accessibilityIdentifier("no-audio-to-retry")
                    Button("Delete song", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                        .amphionType(.label)
                        .foregroundStyle(ColorToken.error.color)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("delete-failed-song")
                }
            }
            .confirmationDialog("Delete \u{201C}\(song.title)\u{201D}?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: onDelete)
                    .accessibilityIdentifier("confirm-delete-song")
            } message: {
                Text("This can't be undone.")
            }
        }
    }
}

