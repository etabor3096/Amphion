import Foundation

/// Song pictures kept on this phone after they are fetched, so the Library shows them at once after a relaunch, even
/// offline (US-18). It lives in Caches, so iOS may clear it; a missing picture is fetched again. One file per song,
/// named for the picture's version, so a newer picture from another iPhone is never mistaken for the old one.
struct ArtworkCache: Sendable {
    let directory: URL

    /// The app's cache for one account.
    static func app(owner: String) -> ArtworkCache {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return ArtworkCache(directory: caches.appending(path: "Artwork").appending(path: safe(owner)))
    }

    func read(songID: String, version: Int64) -> Data? {
        try? Data(contentsOf: file(songID: songID, version: version))
    }

    /// Saves the picture and removes any older one of the same song.
    func write(_ data: Data, songID: String, version: Int64) {
        remove(songID: songID)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file(songID: songID, version: version), options: .atomic)
    }

    func remove(songID: String) {
        let prefix = "\(Self.safe(songID))-"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        for name in names where name.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: directory.appending(path: name))
        }
    }

    private func file(songID: String, version: Int64) -> URL {
        directory.appending(path: "\(Self.safe(songID))-\(version).jpg")
    }

    /// IDs are Firebase IDs and UUIDs; anything else is kept out of the path.
    private static func safe(_ id: String) -> String {
        String(id.map { $0.isLetter || $0.isNumber || $0 == "_" ? $0 : "_" })
    }
}
