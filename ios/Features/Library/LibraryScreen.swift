import SwiftUI

/// The user's songs, newest first, live from Firestore (US-02, US-06, P7-01). Processing, Ready and Failed change on
/// the card as the service works, with no refresh. A Ready song opens its tab, read from the cloud. Each card's More
/// menu, or a long press on the card, offers Edit details, Move to Folder and Delete (US-03, P7-02). Folder chips with
/// song counts narrow the list to one folder (US-16, P7-03). Search, a filter menu and sort narrow and order it further
/// (US-17, P7-04).
struct LibraryScreen: View {
    @Environment(SongsModel.self) private var cloud
    /// Opens Add Song, from the empty Library.
    var onAddSong: () -> Void = {}
    @State private var editing: Song?
    @State private var deleting: Song?
    /// The chosen folder chip; `nil` is All Songs.
    @State private var chosenFolderID: String?
    @State private var namingFolder: FolderNaming?
    @State private var deletingFolder: SongFolder?
    @State private var query = LibraryQuery()
    @State private var choosingFilters = false

    /// The chosen folder, while it still exists.
    private var folder: SongFolder? {
        chosenFolderID.flatMap { id in cloud.folders.first { $0.id == id } }
    }

    private var inFolder: [Song] {
        guard let folder else { return cloud.songs }
        return cloud.songs.filter { $0.folderID == folder.id }
    }

    private var shown: [Song] { query.apply(to: inFolder) }

    var body: some View {
        NavigationStack {
            TabScreen(tab: .library) {
                if cloud.hasLoaded, cloud.songs.isEmpty, cloud.folders.isEmpty {
                    EmptyLibrary(onAddSong: onAddSong)
                } else if cloud.hasLoaded {
                    if !cloud.songs.isEmpty {
                        LibrarySearch(query: $query, onFilters: { choosingFilters = true })
                    }
                    FolderChips(
                        chosen: folder, choose: { chosenFolderID = $0?.id },
                        onNew: { namingFolder = .new },
                        onRename: { namingFolder = .rename($0) }, onDelete: { deletingFolder = $0 })
                    if let folder {
                        FolderHeader(
                            folder: folder, onRename: { namingFolder = .rename(folder) },
                            onDelete: { deletingFolder = folder })
                    }
                    if folder != nil, inFolder.isEmpty {
                        EmptyFolder()
                    } else if cloud.songs.isEmpty {
                        EmptyLibrary(onAddSong: onAddSong)
                    } else if shown.isEmpty {
                        NoMatches(search: query.search)
                    }
                }
                VStack(spacing: 12) {
                    ForEach(shown) { song in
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
            .sheet(isPresented: $choosingFilters) {
                FilterSortSheet(query: query, artists: LibraryQuery.artists(in: cloud.songs)) { query = $0 }
            }
            .sheet(item: $editing) { song in
                EditDetailsSheet(song: song) { details in cloud.editDetails(of: song.id, to: details) }
            }
            .sheet(item: $namingFolder) { naming in
                switch naming {
                case .new:
                    FolderNameSheet(title: String(localized: "New folder"), isTaken: { cloud.hasFolder(named: $0) }) { name in
                        if let id = cloud.createFolder(named: name) { chosenFolderID = id }
                    }
                case .rename(let folder):
                    FolderNameSheet(
                        title: String(localized: "Rename folder"), name: folder.name,
                        isTaken: { cloud.hasFolder(named: $0, except: folder.id) }
                    ) { name in cloud.renameFolder(folder.id, to: name) }
                }
            }
            .confirmationDialog(
                deletingFolder.map { String(localized: "Delete \u{201C}\($0.name)\u{201D}?") } ?? "",
                isPresented: Binding(get: { deletingFolder != nil }, set: { if !$0 { deletingFolder = nil } }),
                titleVisibility: .visible, presenting: deletingFolder
            ) { folder in
                Button("Delete folder", role: .destructive) { cloud.deleteFolder(folder.id) }
                    .accessibilityIdentifier("confirm-delete-folder")
            } message: { _ in
                Text("Its songs move to All Songs. No songs are deleted.")
            }
            .confirmationDialog(
                deleting.map { String(localized: "Delete \u{201C}\($0.title)\u{201D}?") } ?? "",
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
                SongCard(song: song, folder: folderName(of: song))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("song-\(song.id)")
        } else {
            SongCard(
                song: song, folder: folderName(of: song), upload: cloud.uploads[song.id],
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

    private func folderName(of song: Song) -> String? {
        song.folderID.flatMap { id in cloud.folders.first { $0.id == id }?.name }
    }

    /// The More menu (demo `03-library`). Move to Folder shows once there is a folder; Delete asks first.
    @ViewBuilder
    private func actions(for song: Song) -> some View {
        Button("Edit details", systemImage: "pencil") { editing = song }
            .accessibilityIdentifier("edit-details")
        if !cloud.folders.isEmpty {
            Picker(selection: Binding(get: { song.folderID }, set: { cloud.move(song.id, to: $0) })) {
                Text("All Songs (no folder)").tag(String?.none)
                ForEach(cloud.folders) { folder in
                    Text(folder.name).tag(Optional(folder.id))
                }
            } label: {
                Label("Move to Folder", systemImage: "folder")
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("move-to-folder")
        }
        Button("Delete", systemImage: "trash", role: .destructive) { deleting = song }
            .accessibilityIdentifier("delete-song")
    }
}

/// Which folder sheet is open.
private enum FolderNaming: Identifiable {
    case new
    case rename(SongFolder)

    var id: String {
        switch self {
        case .new: "new"
        case .rename(let folder): "rename-\(folder.id)"
        }
    }
}

/// A new user's Library (demo `EmptyLibrary`).
private struct EmptyLibrary: View {
    let onAddSong: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "music.note")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(ReadableColor.primary.color)
                .frame(width: 64, height: 64)
                .background(ColorToken.primary.color.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            Text("No songs yet")
                .amphionType(.subheading)
                .accessibilityAddTraits(.isHeader)
            Text(
                "Record or upload a song to get your first tab. A tab shows which string and fret to play for each note.")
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
    /// The name of the folder the song is in.
    var folder: String? = nil
    var upload: SongsModel.Upload? = nil
    var hasAudio = true
    var onRetry: () -> Void = {}
    /// Asks the Library to confirm, then delete.
    var onDelete: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The artwork beside the text, or above it at the accessibility text sizes so the text keeps the card's width.
    private var layout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))
    }

    var body: some View {
        layout {
            SongArtwork(song: song, size: 56)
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
                if let folder {
                    Label(folder, systemImage: "folder")
                        .amphionType(.caption)
                        .foregroundStyle(ColorToken.muted.color)
                        .accessibilityLabel("Folder: \(folder)")
                        .accessibilityIdentifier("song-folder")
                }
                if song.status == .ready {
                    readyDetails
                    toCheck
                }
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
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            ForEach(details) { detail in
                (Text(detail.title).bold() + Text(" \(detail.value)"))
                    .amphionType(.caption)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("song-details")
    }

    /// How many notes and chords still show a "?" (US-10), for example "3 notes to check" (Elijah's wording, 2026-12-12,
    /// as in POLICY.md). The song record keeps only the total (`flaggedCount`, `firebase/SCHEMA.md`), so a flagged chord
    /// name counts as one of the notes. Nothing when there are none.
    @ViewBuilder
    private var toCheck: some View {
        if let count = song.flaggedCount, count > 0 {
            let text = count == 1 ? String(localized: "1 note to check") : String(localized: "\(count) notes to check")
            Label(text, systemImage: "exclamationmark.triangle")
                .amphionType(.caption)
                .foregroundStyle(ColorToken.text.color)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(ColorToken.warning.color.opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(ColorToken.warning.color.opacity(0.35)))
                .padding(.top, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(text)
                .accessibilityIdentifier("song-to-check")
        }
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
                    .foregroundStyle(ReadableColor.error.color)
                    .accessibilityIdentifier("upload-failed")
                Button("Retry upload", action: onRetry)
                    .amphionType(.label)
                    .foregroundStyle(ReadableColor.primary.color)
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
                    .foregroundStyle(ReadableColor.error.color)
                    .accessibilityIdentifier("processing-failed")
                if hasAudio {
                    Button("Retry", systemImage: "arrow.clockwise", action: onRetry)
                        .amphionType(.label)
                        .foregroundStyle(ReadableColor.primary.color)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("retry-processing")
                } else {
                    Text("Its audio isn't on this iPhone anymore, so it can't be tried again.")
                        .amphionType(.caption)
                        .foregroundStyle(ColorToken.muted.color)
                        .accessibilityIdentifier("no-audio-to-retry")
                    Button("Delete song", systemImage: "trash", role: .destructive, action: onDelete)
                        .amphionType(.label)
                        .foregroundStyle(ReadableColor.error.color)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("delete-failed-song")
                }
            }
        }
    }
}

