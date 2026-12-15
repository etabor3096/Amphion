import Foundation
import Observation

/// A Ready song's tab with the user's edits (US-11, P6-05). Each change is written to the stored chunks it touched, and
/// only those; Undo takes the changes back one at a time, newest first, and writes that too. The undo history lasts
/// for this app session only: it is never saved.
@MainActor
@Observable
final class TabEditor {
    private(set) var data: TabData
    /// The tab before each edit, oldest first.
    private(set) var history: [TabData] = []
    let chunking: TabChunking
    @ObservationIgnored private let write: @MainActor ([ChunkEdit], Int) -> Void

    /// `write` stores the changed chunks. It is called once per edit or undo, with the chunks that changed and the tab's
    /// new `flaggedCount`, so the Library card's "notes to check" count stays the same as the Song screen's markers.
    init(_ tab: StoredTab, write: @escaping @MainActor (_ edits: [ChunkEdit], _ flaggedCount: Int) -> Void) {
        data = tab.data
        chunking = tab.chunking
        self.write = write
    }

    var canUndo: Bool { !history.isEmpty }

    /// Shows and saves a new version of the tab. A change that changes nothing is not an edit.
    func change(to next: TabData) {
        guard next != data else { return }
        history.append(data)
        save(next)
    }

    /// Takes back the newest edit.
    func undo() {
        guard let previous = history.popLast() else { return }
        save(previous)
    }

    private func save(_ next: TabData) {
        let edits = chunking.edits(from: data, to: next)
        data = next
        if !edits.isEmpty { write(edits, next.flaggedCount) }
    }
}
