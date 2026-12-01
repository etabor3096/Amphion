import AVFoundation
import CryptoKit
import Foundation

/// A song's audio as kept on this phone (RC-19).
struct StoredAudio: Equatable, Sendable {
    let songID: String
    /// The kept file. Don't save this path: the app's folder can move when the app is updated.
    let url: URL
    /// Lowercase hex SHA-256 of the file's bytes, the same form as `audioSha256` in the tab data.
    let sha256: String
    /// The length in seconds, as AVFoundation reads it from the file.
    let duration: TimeInterval
}

enum LocalAudioStoreError: Error, Equatable {
    case invalidSongID
    case alreadyStored
    /// The song was deleted while its audio was being stored, so nothing was kept.
    case deletedWhileStoring
    /// The file has no audio the phone can decode.
    case unreadableAudio
    /// The audio is longer than the caller allows, so nothing was kept.
    case tooLong(duration: TimeInterval)
}

/// Keeps the exact audio file of each song, so playback uses the file the tab was timed against (RC-19, rule A4).
///
/// Files are copied byte for byte, never trimmed or re-encoded. Each song has its own folder holding the audio and a
/// small record with its fingerprint and duration. The store is excluded from iCloud and computer backups, because
/// audio leaves the phone only to be processed (`POLICY.md`). Use one store for each directory.
actor LocalAudioStore {
    private struct Record: Codable {
        let fileName: String
        let sha256: String
        let duration: TimeInterval
    }

    private static let recordName = "record.json"

    private let directory: URL
    private let readDuration: @Sendable (URL) async throws -> TimeInterval
    private let files = FileManager.default
    /// The `store` call in progress for each song. Other calls can run while it reads the duration, and `delete` removes
    /// the entry to tell it not to keep the audio.
    private var storing: [String: UUID] = [:]

    /// Tests pass their own `readDuration` to control what happens while a file is being stored.
    init(
        directory: URL,
        readDuration: @escaping @Sendable (URL) async throws -> TimeInterval = { url in
            try await LocalAudioStore.duration(ofAudioAt: url)
        }
    ) {
        self.directory = directory
        self.readDuration = readDuration
    }

    /// The one store the app uses. It fails only if iOS can't provide the Application Support folder.
    static let app = Result { LocalAudioStore(directory: try defaultDirectory()) }

    /// The app's store, in Application Support, which iOS doesn't clear to free space.
    static func defaultDirectory() throws -> URL {
        try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "LocalAudio", directoryHint: .isDirectory)
    }

    /// Copies `source` into the store. It never replaces audio already stored, or being stored, for the song; delete that
    /// first. `delete` also clears a folder left without a record. The file's extension must fit its format. Audio longer
    /// than `longestAllowed` seconds is not kept.
    ///
    /// For a file picked outside the app, the caller must start and stop its security-scoped access around this call.
    @discardableResult
    func store(
        fileAt source: URL, songID: String, longestAllowed: TimeInterval = .infinity
    ) async throws -> StoredAudio {
        let folder = try folder(for: songID)
        guard storing[songID] == nil, !files.fileExists(atPath: folder.path) else {
            throw LocalAudioStoreError.alreadyStored
        }
        let call = UUID()
        storing[songID] = call
        defer {
            if storing[songID] == call { storing[songID] = nil }
        }

        // The copy is prepared elsewhere and moved into place last, so a failure leaves no half-stored song.
        let staging = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staging) }

        // Copying a link would store the link, not the audio.
        let original = source.resolvingSymlinksInPath()
        // The extension is kept because it tells the audio decoder what the file is.
        let fileExtension = original.pathExtension
        let fileName = fileExtension.isEmpty ? "audio" : "audio.\(fileExtension)"
        let copy = staging.appending(path: fileName)
        try files.copyItem(at: original, to: copy)

        // Both are measured on the copy, which is the file that gets played. The length comes first, so a file that is
        // too long is never read all the way through.
        let duration = try await readDuration(copy)
        guard duration <= longestAllowed else { throw LocalAudioStoreError.tooLong(duration: duration) }
        let record = Record(
            fileName: fileName,
            sha256: try Self.fingerprint(ofFileAt: copy),
            duration: duration
        )
        guard storing[songID] == call else { throw LocalAudioStoreError.deletedWhileStoring }
        try JSONEncoder().encode(record).write(to: staging.appending(path: Self.recordName))

        try prepareDirectory()
        try files.moveItem(at: staging, to: folder)
        return stored(record, songID: songID, folder: folder)
    }

    /// The record for a song, or `nil` if the song was never stored here or was deleted. The audio file may have gone
    /// missing or changed since; check `matches` before synced playback.
    func lookup(songID: String) throws -> StoredAudio? {
        let folder = try folder(for: songID)
        let recordURL = folder.appending(path: Self.recordName)
        guard files.fileExists(atPath: recordURL.path) else { return nil }
        let record = try JSONDecoder().decode(Record.self, from: Data(contentsOf: recordURL))
        return stored(record, songID: songID, folder: folder)
    }

    /// Whether the song's audio is here and its bytes still have the stored fingerprint. Pass `sha256` to also require
    /// the fingerprint saved elsewhere, such as in the song record. Anything missing or unreadable is not a match.
    func matches(songID: String, sha256 expected: String? = nil) -> Bool {
        guard let audio = try? lookup(songID: songID),
            let current = try? Self.fingerprint(ofFileAt: audio.url)
        else { return false }
        return current == audio.sha256 && (expected == nil || current == expected)
    }

    /// Removes the song's audio and record, and stops a `store` in progress from keeping it. Does nothing if there is
    /// neither.
    func delete(songID: String) throws {
        let folder = try folder(for: songID)
        storing[songID] = nil
        guard files.fileExists(atPath: folder.path) else { return }
        try files.removeItem(at: folder)
    }

    /// Reads in pieces, so a large file is never held in memory all at once.
    static func fingerprint(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        var more = true
        while more {
            // Without a pool for each pass, the pieces already read stay in memory until the whole file is done.
            more = try autoreleasepool {
                guard let piece = try handle.read(upToCount: 1 << 20), !piece.isEmpty else { return false }
                hasher.update(data: piece)
                return true
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func duration(ofAudioAt url: URL) async throws -> TimeInterval {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        do {
            let (duration, tracks) = try await asset.load(.duration, .tracks)
            let seconds = duration.seconds
            guard tracks.contains(where: { $0.mediaType == .audio }), seconds.isFinite, seconds > 0 else {
                throw LocalAudioStoreError.unreadableAudio
            }
            return seconds
        } catch {
            // A cancelled call says nothing about the file.
            try Task.checkCancellation()
            throw LocalAudioStoreError.unreadableAudio
        }
    }

    /// The song ID becomes a folder name, so only characters that can't change the path are allowed.
    private func folder(for songID: String) throws -> URL {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        guard (1...128).contains(songID.count), songID.unicodeScalars.allSatisfy(allowed.contains) else {
            throw LocalAudioStoreError.invalidSongID
        }
        return directory.appending(path: songID, directoryHint: .isDirectory)
    }

    /// Excluding the store's folder from backups covers everything in it.
    private func prepareDirectory() throws {
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    private func stored(_ record: Record, songID: String, folder: URL) -> StoredAudio {
        StoredAudio(
            songID: songID,
            url: folder.appending(path: record.fileName),
            sha256: record.sha256,
            duration: record.duration
        )
    }
}
