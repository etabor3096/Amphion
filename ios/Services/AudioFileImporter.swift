import AVFoundation

/// Checks a picked file's type and length on the phone, and keeps an accepted one in the local audio store
/// (US-05, RC-07).
struct AudioFileImporter: Sendable {
    let store: LocalAudioStore

    /// Nothing is kept unless this returns. It throws `AudioImportError`, or `CancellationError` if cancelled.
    func importFile(at url: URL, songID: String = UUID().uuidString) async throws -> StoredAudio {
        // A file picked outside the app can be read only between these two calls. It returns `false` for the app's own
        // files, which need neither.
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isScoped { url.stopAccessingSecurityScopedResource() }
        }

        let file = url.resolvingSymlinksInPath()
        guard let type = AudioFileType(fileExtension: file.pathExtension) else {
            throw AudioImportError.unsupportedType
        }
        do {
            guard try await Self.contents(ofFileAt: file, are: type) else {
                throw AudioImportError.unsupportedType
            }
            return try await store.store(fileAt: file, songID: songID, longestAllowed: SongLength.longestAccepted)
        } catch let error as AudioImportError {
            throw error
        } catch LocalAudioStoreError.unreadableAudio {
            throw AudioImportError.unsupportedType
        } catch LocalAudioStoreError.tooLong(let duration) {
            throw AudioImportError.tooLong(duration: duration)
        } catch {
            try Task.checkCancellation()
            throw AudioImportError.couldNotAdd
        }
    }

    /// A file's name can say anything, and AVFoundation will play some other formats under these extensions, so the
    /// contents are checked too. Throws if the file can't be read.
    private static func contents(ofFileAt url: URL, are type: AudioFileType) async throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let header = [UInt8](try handle.read(upToCount: 12) ?? Data())
        func has(_ text: String, at offset: Int) -> Bool {
            header.dropFirst(offset).starts(with: text.utf8)
        }

        switch type {
        case .wav:
            return has("RIFF", at: 0) && has("WAVE", at: 8)
        case .m4a:
            // A video can be made of the same kind of file, so an M4A must not have any.
            guard has("ftyp", at: 4) else { return false }
            return try await holdsNoVideo(url)
        case .mp3:
            // An MP3 can start in several ways, so this asks what kind of audio is inside.
            return try await holdsMP3Audio(url)
        }
    }

    private static func holdsNoVideo(_ url: URL) async throws -> Bool {
        do {
            return try await AVURLAsset(url: url).loadTracks(withMediaType: .video).isEmpty
        } catch {
            // A cancelled call says nothing about the file.
            try Task.checkCancellation()
            return false
        }
    }

    private static func holdsMP3Audio(_ url: URL) async throws -> Bool {
        do {
            guard let track = try await AVURLAsset(url: url).loadTracks(withMediaType: .audio).first,
                let format = try await track.load(.formatDescriptions).first
            else { return false }
            return format.mediaSubType.rawValue == kAudioFormatMPEGLayer3
        } catch {
            try Task.checkCancellation()
            return false
        }
    }
}
