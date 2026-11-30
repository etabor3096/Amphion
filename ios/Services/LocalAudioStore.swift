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
    /// The decoded length in seconds.
    let duration: TimeInterval
}

enum LocalAudioStoreError: Error, Equatable {
    case invalidSongID
    case alreadyStored
    /// The file has no audio the phone can decode.
    case unreadableAudio
}

/// Keeps the exact audio file of each song, so playback uses the file the tab was timed against (RC-19, rule A4).
///
/// Files are copied byte for byte, never trimmed or re-encoded. Each song has its own folder holding the audio and a
/// small record with its fingerprint and duration. The store is excluded from iCloud and computer backups, because
/// audio leaves the phone only to be processed (`POLICY.md`).
actor LocalAudioStore {
    private struct Record: Codable {
        let fileName: String
        let sha256: String
        let duration: TimeInterval
    }

    private static let recordName = "record.json"

    private let directory: URL
    private let files = FileManager.default

    init(directory: URL) {
        self.directory = directory
    }

    /// The app's store, in Application Support, which iOS doesn't clear to free space.
    static func defaultDirectory() throws -> URL {
        try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "LocalAudio", directoryHint: .isDirectory)
    }

    /// Copies `source` into the store. It never replaces audio already stored for the song; delete that first.
    ///
    /// For a file picked outside the app, the caller must start and stop its security-scoped access around this call.
    @discardableResult
    func store(fileAt source: URL, songID: String) async throws -> StoredAudio {
        let folder = try folder(for: songID)
        guard !files.fileExists(atPath: folder.path) else { throw LocalAudioStoreError.alreadyStored }

        // The copy is prepared elsewhere and moved into place last, so a failure leaves no half-stored song.
        let staging = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staging) }

        // The extension is kept because it tells the audio decoder what the file is.
        let fileExtension = source.pathExtension
        let fileName = fileExtension.isEmpty ? "audio" : "audio.\(fileExtension)"
        let copy = staging.appending(path: fileName)
        // Copying a link would store the link, not the audio.
        try files.copyItem(at: source.resolvingSymlinksInPath(), to: copy)

        // Both are measured on the copy, which is the file that gets played.
        let record = Record(
            fileName: fileName,
            sha256: try Self.fingerprint(ofFileAt: copy),
            duration: try await Self.duration(ofAudioAt: copy)
        )
        try JSONEncoder().encode(record).write(to: staging.appending(path: Self.recordName))

        try prepareDirectory()
        do {
            try files.moveItem(at: staging, to: folder)
        } catch where files.fileExists(atPath: folder.path) {
            // Another call stored this song while this one was reading the duration.
            throw LocalAudioStoreError.alreadyStored
        }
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

    /// Removes the song's audio and record. Does nothing if there is none.
    func delete(songID: String) throws {
        let folder = try folder(for: songID)
        guard files.fileExists(atPath: folder.path) else { return }
        try files.removeItem(at: folder)
    }

    /// Reads in pieces, so a large file is never held in memory all at once.
    static func fingerprint(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let piece = try handle.read(upToCount: 1 << 20), !piece.isEmpty {
            hasher.update(data: piece)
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
