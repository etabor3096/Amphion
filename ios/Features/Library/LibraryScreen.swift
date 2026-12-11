import SwiftUI

/// The user's songs, newest first, live from Firestore (US-02, US-06, P7-01). Processing, Ready and Failed change on
/// the card as the service works, with no refresh. A Ready song opens its tab, read from the cloud. Each card's More
/// menu, or a long press on the card, offers Edit details and Delete (US-03, P7-02).
struct LibraryScreen: View {
    @Environment(SongsModel.self) private var cloud
    /// Opens Add Song, from the empty Library.
    var onAddSong: () -> Void = {}
    @State private var editing: Song?
    @State private var deleting: Song?

    var body: some View {
        NavigationStack {
            TabScreen(tab: .library) {
                if cloud.hasLoaded, cloud.songs.isEmpty {
                    EmptyLibrary(onAddSong: onAddSong)
                }
                VStack(spacing: 12) {
                    ForEach(cloud.songs) { song in
                        card(for: song)
                            .contextMenu { actions(for: song) }
                            // Laid over the card rather than inside it, so a tap on it never opens the song.
                            .overlay(alignment: .topTrailing) { moreButton(for: song) }
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Song.self) { song in
                CloudSongScreen(song: song)
            }
            .sheet(item: $editing) { song in
                EditDetailsSheet(song: song) { details in cloud.editDetails(of: song.id, to: details) }
            }
            .confirmationDialog(
                deleting.map { "Delete \u{201C}\($0.title)\u{201D}?" } ?? "",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible, presenting: deleting
            ) { song in
                Button("Delete", role: .destructive) { Task { await cloud.delete(song.id) } }
                    .accessibilityIdentifier("confirm-delete-song")
            } message: { _ in
                Text("This deletes the song, its tab and its audio. It can't be undone.")
            }
        }
    }

    @ViewBuilder
    private func card(for song: Song) -> some View {
        if song.status == .ready {
            NavigationLink(value: song) {
                SongCard(song: song)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("song-\(song.id)")
        } else {
            SongCard(
                song: song, upload: cloud.uploads[song.id],
                hasAudio: !cloud.withoutAudio.contains(song.id),
                onRetry: {
                    // A song the service failed goes back to Processing first; otherwise only the audio is sent again.
                    Task {
                        if song.status == .failed {
                            await cloud.retryProcessing(song.id)
                        } else {
                            await cloud.retry(song.id)
                        }
                    }
                },
                onDelete: { deleting = song }
            )
            // A container, so the card's identifier doesn't replace those of the status and Retry inside.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("song-\(song.id)")
        }
    }

    private func moreButton(for song: Song) -> some View {
        Menu {
            actions(for: song)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(ColorToken.muted.color)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .padding(4)
        .accessibilityLabel("More actions for \(song.title)")
        .accessibilityIdentifier("more-\(song.id)")
    }

    /// The More menu (demo `03-library`). Delete asks first.
    @ViewBuilder
    private func actions(for song: Song) -> some View {
        Button("Edit details", systemImage: "pencil") { editing = song }
            .accessibilityIdentifier("edit-details")
        Button("Delete", systemImage: "trash", role: .destructive) { deleting = song }
            .accessibilityIdentifier("delete-song")
    }
}

/// A new user's Library (demo `EmptyLibrary`).
private struct EmptyLibrary: View {
    let onAddSong: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "music.note")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(ColorToken.primary.color)
                .frame(width: 64, height: 64)
                .background(ColorToken.primary.color.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            Text("No songs yet")
                .amphionType(.subheading)
                .accessibilityAddTraits(.isHeader)
            Text("Record or upload a song to get your first tab.")
                .amphionType(.body)
                .foregroundStyle(ColorToken.muted.color)
                .multilineTextAlignment(.center)
            Button("Record with Mic", systemImage: "mic", action: onAddSong)
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("empty-record")
            Button("Upload Audio File", systemImage: "square.and.arrow.up", action: onAddSong)
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("empty-upload")
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(ColorToken.border.color))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("empty-library")
    }
}

/// A Ready song from the cloud: its tab is read, then the Song screen opens. Until then, or if reading fails, this says
/// so (RC-09: never part of a tab).
private struct CloudSongScreen: View {
    @Environment(SongsModel.self) private var cloud
    let song: Song
    @State private var editor: TabEditor?
    @State private var failed = false

    var body: some View {
        Group {
            if let editor {
                SongScreen(song: song, editor: editor)
            } else if failed {
                VStack(spacing: 14) {
                    Text("Couldn't open this tab. Check your connection and try again.")
                        .amphionType(.bodyLarge)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("tab-load-failed")
                    Button("Try again", systemImage: "arrow.clockwise") { Task { await load() } }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("retry-tab-load")
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(ColorToken.text.color)
                .background(ColorToken.background.color.ignoresSafeArea())
            } else {
                ProgressView("Opening tab…")
                    .amphionType(.body)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ColorToken.background.color.ignoresSafeArea())
                    .accessibilityIdentifier("tab-loading")
            }
        }
        .task { if editor == nil { await load() } }
    }

    private func load() async {
        failed = false
        do {
            editor = try await cloud.editor(for: song)
        } catch {
            failed = true
        }
    }
}

private struct SongCard: View {
    let song: Song
    var upload: SongsModel.Upload? = nil
    var hasAudio = true
    var onRetry: () -> Void = {}
    /// Asks the Library to confirm, then delete.
    var onDelete: () -> Void = {}

    var body: some View {
        HStack(spacing: 14) {
            SongArtwork(size: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title).amphionType(.bodyLarge)
                if let artist = song.artist {
                    Text(artist).amphionType(.caption).foregroundStyle(ColorToken.muted.color)
                }
                Text(
                    "\(song.status.title) · \(AddedDate.label(song.createdAt)) · \(SongLength.text(song.duration))"
                )
                .amphionType(.caption)
                .foregroundStyle(ColorToken.muted.color)
                .accessibilityIdentifier("song-status")
                if song.status == .ready { readyDetails }
                uploadState
                failedState
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Room for the More button the Library lays over this corner.
            Color.clear.frame(width: 24, height: 1)
        }
        .padding(14)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ColorToken.border.color))
        .contentShape(Rectangle())
    }

    /// Key and tempo, or Unknown when the service couldn't find them (RC-11).
    private var readyDetails: some View {
        let details = [SongDetail.key(song.key), SongDetail.tempo(song.bpm)]
        return HStack(spacing: 12) {
            ForEach(details) { detail in
                (Text(detail.title).bold() + Text(" \(detail.value)"))
                    .amphionType(.caption)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("song-details")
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
                    Button("Delete song", systemImage: "trash", role: .destructive, action: onDelete)
                        .amphionType(.label)
                        .foregroundStyle(ColorToken.error.color)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("delete-failed-song")
                }
            }
        }
    }
}

