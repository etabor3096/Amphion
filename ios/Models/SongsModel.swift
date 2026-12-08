import Foundation
import Observation

/// The signed-in user's songs and the uploads still on their way (P3-05).
///
/// Submitting writes the song's record (status Processing) and then uploads the exact local file. An upload that fails
/// keeps the local copy and offers Retry. Uploads not yet finished are remembered on the phone, so they are tried again
/// after the app is closed and reopened.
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

    let owner: String
    @ObservationIgnored private let cloud: SongCloud
    @ObservationIgnored private let makeStore: @Sendable () throws -> LocalAudioStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var watch: SongWatch?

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

    /// Starts the live list and resumes uploads left unfinished last time.
    func start() {
        guard watch == nil else { return }
        watch = cloud.watchSongs(owner: owner) { [weak self] songs in self?.songs = songs }
        for songID in pending where uploads[songID] == nil {
            Task { await retry(songID) }
        }
    }

    func stop() {
        watch?.stop()
        watch = nil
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
            // The local copy is gone, so there is nothing to send. Processing will time out and show Failed (P4-04).
            pending.removeAll { $0 == songID }
            uploads[songID] = nil
            return
        }
        await send(audio)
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
