import Foundation

/// One stored piece of a song's tab (P4-03, `firebase/SCHEMA.md`): `users/{uid}/songs/{songId}/tabs/{part}_{index}`.
/// Chunk `index` of every part covers the same bar range, from `startTime` to `endTime` in song time (RC-18).
struct TabChunk: Codable, Equatable, Sendable {
    enum Part: String, Codable, Sendable { case guitar, bass, chords }

    let schemaVersion: Int
    let part: Part
    let index: Int
    let startTime: Double
    let endTime: Double
    /// The bar the chunk starts on, counting from 0. `nil` when the song has no bars and is chunked by time.
    let firstBar: Int?
    /// Guitar and bass chunks: the notes that start in this range.
    var notes: [TabNote]?
    /// The `chords` chunks: chord segments, beats and downbeats that start in this range.
    var chords: [TabChord]?
    var beats: [Double]?
    var downbeats: [Double]?

    var documentID: String { "\(part.rawValue)_\(index)" }
}

/// What a song record holds once it is Ready, besides the fields the app wrote itself (`firebase/SCHEMA.md`). The service
/// writes these in the same update that sets Ready, after every chunk (ARCHITECTURE.md A5).
struct SongResult: Codable, Equatable, Sendable {
    let status: SongStatus
    let schemaVersion: Int
    /// `nil` means Unknown (RC-11). So do `bpm` and `tuningOffsetCents`.
    let key: String?
    let bpm: Double?
    let tuningOffsetCents: Double?
    let beatsPerBar: Int?
    /// How many chunks each part in `parts` has.
    let chunkCount: Int
    /// The note parts that were found. A part left out shows as not found ("No bass part found", US-08).
    let parts: [TabChunk.Part]
}

enum TabChunkError: Error, Equatable {
    case notReady
    case unsupportedVersion(Int)
    /// A chunk the record counts is not there, so the tab would be partial (RC-09).
    case missingChunk(String)
}

extension TabData {
    /// The whole tab from a Ready record and its chunks: the same document the analysis wrote (RC-20). Refuses a
    /// partial tab or a format this app doesn't know rather than show it wrong.
    init(result: SongResult, chunks: [TabChunk], audioSha256: String) throws(TabChunkError) {
        guard result.status == .ready else { throw .notReady }
        guard result.schemaVersion == TabData.supportedSchemaVersion else {
            throw .unsupportedVersion(result.schemaVersion)
        }
        if let newer = chunks.first(where: { $0.schemaVersion != TabData.supportedSchemaVersion }) {
            throw .unsupportedVersion(newer.schemaVersion)
        }
        let byID = Dictionary(chunks.map { ($0.documentID, $0) }, uniquingKeysWith: { first, _ in first })

        func ordered(_ part: TabChunk.Part) throws(TabChunkError) -> [TabChunk] {
            var list: [TabChunk] = []
            for index in 0..<result.chunkCount {
                let id = "\(part.rawValue)_\(index)"
                guard let chunk = byID[id] else { throw .missingChunk(id) }
                list.append(chunk)
            }
            return list
        }

        let grid = try ordered(.chords)
        guard let last = grid.last else { throw .missingChunk("chords_0") }
        func tab(_ part: TabChunk.Part) throws(TabChunkError) -> InstrumentTab? {
            guard result.parts.contains(part) else { return nil }
            return InstrumentTab(notes: try ordered(part).flatMap { $0.notes ?? [] })
        }

        self.init(
            schemaVersion: result.schemaVersion,
            audioSha256: audioSha256,
            duration: last.endTime,
            key: result.key,
            bpm: result.bpm,
            tuningOffsetCents: result.tuningOffsetCents,
            beatsPerBar: result.beatsPerBar,
            beats: grid.flatMap { $0.beats ?? [] },
            downbeats: grid.flatMap { $0.downbeats ?? [] },
            chords: grid.flatMap { $0.chords ?? [] },
            guitar: try tab(.guitar),
            bass: try tab(.bass))
    }
}
