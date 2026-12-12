import Foundation
import Observation

/// The signed-in user's songs and the uploads still on their way (P3-05, P4-04).
///
/// Submitting writes the song's record (status Processing) and then uploads the exact local file. An upload that fails
/// keeps the local copy and offers Retry. Uploads not yet finished are remembered on the phone, so they are tried again
/// after the app is closed and reopened. A song the service failed can be retried from the copy on this phone, or deleted
/// when that copy is gone.
@MainActor
@Observable
final class SongsModel {
    enum Upload: Equatable {
        case sending(Double)
        case failed(UploadFailure)
    }

    /// Newest first.
    private(set) var songs: [Song] = []
    /// Only songs whose audio hasn't reached the cloud yet.
    private(set) var uploads: [String: Upload] = [:]
    /// Failed songs whose audio is no longer on this phone, so they can't be retried, only deleted.
    private(set) var withoutAudio: Set<String> = []
    /// True once the first list has arrived, so an empty Library means no songs rather than not loaded yet.
    private(set) var hasLoaded = false
    /// The user's folders, oldest first (US-16).
    private(set) var folders: [SongFolder] = []

    let owner: String
    @ObservationIgnored private let cloud: SongCloud
    @ObservationIgnored private let makeStore: @Sendable () throws -> LocalAudioStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var watch: SongWatch?
    @ObservationIgnored private var folderWatch: SongWatch?
    @ObservationIgnored private var resumed = false
    /// Each opened song's tab with its undo history, for this app session only (US-11, P6-05).
    @ObservationIgnored private var editors: [String: TabEditor] = [:]

    init(
        owner: String, cloud: SongCloud, defaults: UserDefaults = .standard,
        makeStore: @escaping @Sendable () throws -> LocalAudioStore = { try LocalAudioStore.app.get() }
    ) {
        self.owner = owner
        self.cloud = cloud
        self.defaults = defaults
        self.makeStore = makeStore
    }

    private var pendingKey: String { "pendingUploads.\(owner)" }

    /// Song IDs whose upload hasn't finished, kept per account.
    private(set) var pending: [String] {
        get { defaults.stringArray(forKey: pendingKey) ?? [] }
        set { defaults.set(newValue, forKey: pendingKey) }
    }

    /// Starts the live list. Uploads left unfinished last time are resumed once the list first arrives.
    func start() {
        guard watch == nil else { return }
        watch = cloud.watchSongs(owner: owner) { [weak self] songs in self?.received(songs) }
        folderWatch = cloud.watchFolders(owner: owner) { [weak self] folders in self?.folders = folders }
    }

    func stop() {
        watch?.stop()
        watch = nil
        folderWatch?.stop()
        folderWatch = nil
    }

    private func received(_ songs: [Song]) {
        self.songs = songs
        hasLoaded = true
        let status = Dictionary(songs.map { ($0.id, $0.status) }, uniquingKeysWith: { first, _ in first })
        // A song that is Ready or Failed no longer waits for its audio: an upload now would only be thrown away. A failed
        // song is offered Retry instead (P4-04).
        for songID in pending where status[songID].map({ $0 != .processing }) ?? false {
            if case .sending = uploads[songID] { continue }
            pending.removeAll { $0 == songID }
            uploads[songID] = nil
        }
        if !resumed {
            resumed = true
            // A song not in the list yet may be one whose record write is still queued on this phone: send it too.
            for songID in pending where uploads[songID] == nil {
                Task { await retry(songID) }
            }
        }
        let failed = songs.filter { $0.status == .failed }.map(\.id)
        Task { await checkLocalAudio(of: failed) }
    }

    private func checkLocalAudio(of songIDs: [String]) async {
        let store = try? makeStore()
        var missing: Set<String> = []
        for songID in songIDs {
            let audio = try? await store?.lookup(songID: songID)
            if audio == nil { missing.insert(songID) }
        }
        withoutAudio = missing
    }

    /// The user chose Make Tab: the record is written, then the file is sent.
    func submit(_ draft: SongDraft) async {
        if !pending.contains(draft.audio.songID) { pending.append(draft.audio.songID) }
        cloud.createSong(draft, owner: owner)
        await send(draft.audio)
    }

    /// Sends the song's audio again from the copy on this phone.
    func retry(_ songID: String) async {
        if case .sending = uploads[songID] { return }
        uploads[songID] = .sending(0)
        guard let audio = try? await makeStore().lookup(songID: songID) else {
            // The local copy is gone, so there is nothing to send. The watchdog fails the song, which then offers
            // Delete (P4-04).
            pending.removeAll { $0 == songID }
            uploads[songID] = nil
            return
        }
        await send(audio)
    }

    /// Retry for a song the service failed (US-06, P4-04): the song goes back to Processing, then the copy on this phone
    /// is sent again. Without that copy the song can only be deleted.
    func retryProcessing(_ songID: String) async {
        if case .sending = uploads[songID] { return }
        uploads[songID] = .sending(0)
        guard let audio = try? await makeStore().lookup(songID: songID) else {
            uploads[songID] = nil
            withoutAudio.insert(songID)
            return
        }
        if !pending.contains(songID) { pending.append(songID) }
        do throws(UploadFailure) {
            try await cloud.retryProcessing(songID: songID, owner: owner)
        } catch {
            uploads[songID] = .failed(error)
            return
        }
        await send(audio)
    }

    /// A Ready song's tab, read from the cloud to open it (P7-01), ready for edits that are saved to its chunks (P6-05).
    /// Reopened in the same session, it keeps its undo history, unless the stored tab is no longer the one it was left at.
    func editor(for song: Song) async throws -> TabEditor {
        let stored = try await cloud.tab(songID: song.id, owner: owner)
        if let kept = editors[song.id], kept.data == stored.data, kept.chunking == stored.chunking { return kept }
        let cloud = cloud
        let owner = owner
        let editor = TabEditor(stored) { [weak self] edits, flaggedCount in
            cloud.saveTab(edits, flaggedCount: flaggedCount, songID: song.id, owner: owner)
            // The card shows the new count at once, like a new name; the live list confirms it.
            if let index = self?.songs.firstIndex(where: { $0.id == song.id }) {
                self?.songs[index].flaggedCount = flaggedCount
            }
        }
        editors[song.id] = editor
        return editor
    }

    /// Saves a new name and artist (US-03). The card shows them at once; the write is kept on the phone until the cloud
    /// has it, so the new name is still there after a relaunch.
    func editDetails(of songID: String, to details: SongDetailsEdit) {
        cloud.updateDetails(details, songID: songID, owner: owner)
        if let index = songs.firstIndex(where: { $0.id == songID }) {
            songs[index].title = details.title
            songs[index].artist = details.artist
        }
    }

    /// Deletes the song from the cloud (its record, tab, artwork and any upload) and its audio from this phone (US-03).
    func delete(_ songID: String) async {
        cloud.deleteSong(songID: songID, owner: owner)
        pending.removeAll { $0 == songID }
        uploads[songID] = nil
        withoutAudio.remove(songID)
        editors[songID] = nil
        songs.removeAll { $0.id == songID }
        try? await makeStore().delete(songID: songID)
    }

    // MARK: Folders (US-16, DD-11). Each change shows at once; the write reaches the cloud when it can.

    /// How many songs are in the folder; `nil` counts every song (All Songs).
    func count(in folderID: String?) -> Int {
        guard let folderID else { return songs.count }
        return songs.filter { $0.folderID == folderID }.count
    }

    /// Whether another folder already has this name, ignoring capitals, so two chips never read the same.
    func hasFolder(named name: String, except folderID: String? = nil) -> Bool {
        folders.contains { $0.id != folderID && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Makes a folder and returns its ID, or `nil` when the name is blank, too long or taken.
    @discardableResult
    func createFolder(named text: String) -> String? {
        guard let name = SongFolder.validName(text), !hasFolder(named: name) else { return nil }
        let folderID = cloud.createFolder(named: name, owner: owner)
        if !folders.contains(where: { $0.id == folderID }) { folders.append(SongFolder(id: folderID, name: name)) }
        return folderID
    }

    func renameFolder(_ folderID: String, to text: String) {
        guard let name = SongFolder.validName(text), !hasFolder(named: name, except: folderID),
            let index = folders.firstIndex(where: { $0.id == folderID })
        else { return }
        cloud.renameFolder(folderID, to: name, owner: owner)
        folders[index].name = name
    }

    /// Deletes the folder. Its songs move back to All Songs; none is deleted (US-16).
    func deleteFolder(_ folderID: String) {
        let songIDs = songs.filter { $0.folderID == folderID }.map(\.id)
        cloud.deleteFolder(folderID, movingOut: songIDs, owner: owner)
        folders.removeAll { $0.id == folderID }
        for index in songs.indices where songs[index].folderID == folderID {
            songs[index].folderID = nil
        }
    }

    /// Puts the song in a folder, or back in All Songs only with `nil`.
    func move(_ songID: String, to folderID: String?) {
        guard let index = songs.firstIndex(where: { $0.id == songID }), songs[index].folderID != folderID else { return }
        cloud.moveSong(songID, to: folderID, owner: owner)
        songs[index].folderID = folderID
    }

    private func send(_ audio: StoredAudio) async {
        let songID = audio.songID
        uploads[songID] = .sending(0)
        do throws(UploadFailure) {
            try await cloud.upload(audio, owner: owner) { [weak self] fraction in
                if case .sending = self?.uploads[songID] { self?.uploads[songID] = .sending(fraction) }
            }
            uploads[songID] = nil
            pending.removeAll { $0 == songID }
        } catch {
            uploads[songID] = .failed(error)
        }
    }
}
