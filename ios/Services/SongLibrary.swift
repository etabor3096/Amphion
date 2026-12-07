import Foundation

/// A song and its tab, ready to open.
struct ReadySong: Hashable, Sendable {
    let song: Song
    let data: TabData

    static func == (lhs: ReadySong, rhs: ReadySong) -> Bool {
        lhs.song == rhs.song && lhs.data == rhs.data
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(song)
    }
}
