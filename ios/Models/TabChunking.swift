import Foundation

/// How a Ready song's tab is cut into stored chunks (P4-03, `firebase/SCHEMA.md`), so an edit is written back to the one
/// chunk that holds it (P6-05). Each note and chord is in the chunk where it starts, by the same rule the processing
/// service uses (`pipeline/function/results.py`, `_index`).
struct TabChunking: Equatable, Sendable {
    /// The song time each chunk starts at, by index. Chunk 0 starts at 0.
    let starts: [Double]

    init(starts: [Double]) {
        self.starts = starts.isEmpty ? [0] : starts
    }

    /// The chunk an item starting at `time` belongs to: the last chunk that starts at or before it.
    func index(of time: Double) -> Int {
        starts.lastIndex { $0 <= time } ?? 0
    }

    /// The chunks whose notes or chords differ between two versions of the tab, with their new contents. A chunk
    /// nothing changed in is left out, so only the edited chunks are written.
    func edits(from old: TabData, to new: TabData) -> [ChunkEdit] {
        var edits: [ChunkEdit] = []
        for (part, before, after) in [
            (TabChunk.Part.guitar, old.guitar?.notes, new.guitar?.notes), (.bass, old.bass?.notes, new.bass?.notes),
        ] {
            // A part that was not found has no chunks to write.
            guard let before, let after else { continue }
            let was = split(before)
            for (index, notes) in split(after).enumerated() where notes != was[index] {
                edits.append(ChunkEdit(part: part, index: index, content: .notes(notes)))
            }
        }
        let was = split(old.chords)
        for (index, chords) in split(new.chords).enumerated() where chords != was[index] {
            edits.append(ChunkEdit(part: .chords, index: index, content: .chords(chords)))
        }
        return edits
    }

    /// The tab with the chunks' new contents in place of their old ones.
    func applying(_ edits: [ChunkEdit], to data: TabData) -> TabData {
        var data = data
        for edit in edits {
            switch (edit.part, edit.content) {
            case (.guitar, .notes(let notes)):
                guard let old = data.guitar?.notes else { continue }
                data.guitar = InstrumentTab(notes: replacing(chunk: edit.index, in: old, with: notes))
            case (.bass, .notes(let notes)):
                guard let old = data.bass?.notes else { continue }
                data.bass = InstrumentTab(notes: replacing(chunk: edit.index, in: old, with: notes))
            case (.chords, .chords(let chords)):
                data.chords = replacing(chunk: edit.index, in: data.chords, with: chords)
            default:
                continue
            }
        }
        return data
    }

    /// The items of each chunk, in their order in the tab.
    private func split<Item: HasStartTime>(_ items: [Item]) -> [[Item]] {
        var chunks = Array(repeating: [Item](), count: starts.count)
        for item in items {
            chunks[index(of: item.startTime)].append(item)
        }
        return chunks
    }

    private func replacing<Item: HasStartTime>(chunk: Int, in items: [Item], with new: [Item]) -> [Item] {
        var chunks = split(items)
        guard chunks.indices.contains(chunk) else { return items }
        chunks[chunk] = new
        return chunks.flatMap { $0 }
    }
}

private protocol HasStartTime { var startTime: Double { get } }
extension TabNote: HasStartTime {}
extension TabChord: HasStartTime {}

/// New contents for one stored chunk: `notes` for a guitar or bass chunk, `chords` for a chords chunk. These are the
/// only fields the app may change in a chunk (`firebase/SCHEMA.md`).
struct ChunkEdit: Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case notes([TabNote])
        case chords([TabChord])
    }

    let part: TabChunk.Part
    let index: Int
    let content: Content

    var documentID: String { "\(part.rawValue)_\(index)" }
}

/// A Ready song's tab as it is stored: the joined tab and how it is chunked.
struct StoredTab: Equatable, Sendable {
    var data: TabData
    let chunking: TabChunking
}

extension StoredTab {
    /// Joins a Ready record and its chunks (`TabData.init(result:chunks:audioSha256:)`) and keeps where each chunk starts.
    init(result: SongResult, chunks: [TabChunk], audioSha256: String) throws(TabChunkError) {
        let data = try TabData(result: result, chunks: chunks, audioSha256: audioSha256)
        let grid = chunks.filter { $0.part == .chords }.sorted { $0.index < $1.index }
        self.init(data: data, chunking: TabChunking(starts: grid.map(\.startTime)))
    }
}
