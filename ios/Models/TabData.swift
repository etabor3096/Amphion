import Foundation

/// The tab for one song, as the analysis writes it (RC-20, `pipeline/rc20.schema.json`, schema version 1).
/// Every time is song time: seconds from the start of the audio file (RC-18).
struct TabData: Codable, Equatable, Sendable {
    static let supportedSchemaVersion = 1

    let schemaVersion: Int
    let audioSha256: String
    let duration: Double
    /// `nil` means Unknown (RC-11). So do `bpm` and `tuningOffsetCents`.
    let key: String?
    let bpm: Double?
    let tuningOffsetCents: Double?
    /// `nil` when no full bar was found.
    let beatsPerBar: Int?
    let beats: [Double]
    let downbeats: [Double]
    var chords: [TabChord]
    /// `nil` when no guitar part was found.
    var guitar: InstrumentTab?
    /// `nil` when no bass part was found.
    var bass: InstrumentTab?

    /// Reads the JSON the pipeline writes. A different schema version is refused rather than half understood.
    static func decode(_ data: Data) throws -> TabData {
        struct Version: Decodable { let schemaVersion: Int }
        let version = try JSONDecoder().decode(Version.self, from: data).schemaVersion
        guard version == supportedSchemaVersion else { throw TabDataError.unsupportedVersion(version) }
        return try JSONDecoder().decode(TabData.self, from: data)
    }
}

enum TabDataError: Error, Equatable {
    case unsupportedVersion(Int)
}

struct InstrumentTab: Codable, Equatable, Sendable {
    var notes: [TabNote]
}

struct TabNote: Codable, Equatable, Identifiable, Sendable {
    let id: String
    var startTime: Double
    var duration: Double
    /// 1 is the highest-pitched string. `nil`, together with `fret`, when the note has no playable position.
    var string: Int?
    var fret: Int?
    var pitch: Int
    var confidence: Double
    var edited: Bool
}

struct TabChord: Codable, Equatable, Identifiable, Sendable {
    let id: String
    var startTime: Double
    var endTime: Double
    var name: String
    var confidence: Double?
    var edited: Bool
}
