import SwiftUI

/// Where each tab row sits in the scrolled tab, keyed by the row's scroll id. A row reports where it is only while it is
/// on screen: a lazy stack lays out rows it is preparing off screen at places they will not be drawn.
struct RowFramesKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Keeps the tab moving with the playhead while a song plays (#184, US-12). An invisible marker moves down the tab with
/// the song: it is one row above the playhead's row as the row starts, and reaches that row's top as the song moves on
/// to the next. Each screen refresh the tab scrolls the marker to the top of the screen, so the tab moves smoothly at
/// the song's pace, at any practice speed, instead of jumping a row at a time. The row being played is always on screen
/// in full, with the next row below it: it starts a row down and reaches the top just as the playhead leaves it. It reads the player's clock
/// and keeps no time of its own (A1). Only this view reads `time`, so the rows are not redrawn as it changes.
struct PlayheadFollower: View {
    static let markerID = "playhead-marker"
    /// The marker is scrolled to the top of the screen.
    static let anchor = UnitPoint.top
    /// Space kept above the row being played when it reaches the top.
    static let margin: CGFloat = 12

    let player: SongPlayer
    let rowIDs: [String]
    let frames: [String: CGRect]
    let rowSpacing: CGFloat
    /// False while the user has scrolled away, while paused, while a scroll is catching up, or with Reduce Motion.
    let isFollowing: Bool
    let scroll: ScrollViewProxy

    var body: some View {
        let y = Self.markerY(
            time: player.time, layout: player.layout, rowIDs: rowIDs, frames: frames, spacing: rowSpacing)
        Color.clear
            .frame(width: 1, height: 1)
            .id(Self.markerID)
            .padding(.top, y ?? 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: y) {
                guard isFollowing, y != nil else { return }
                scroll.scrollTo(Self.markerID, anchor: Self.anchor)
            }
    }

    /// Where the marker goes in the tab: a row's height (to the next row) plus a margin above the playhead's row as the
    /// row starts, moving down the same share of a row as the song has moved across it. Nil until the row has been laid
    /// out.
    static func markerY(
        time: Double, layout: TabLayout, rowIDs: [String], frames: [String: CGRect], spacing: CGFloat
    ) -> CGFloat? {
        guard layout.hasNotes, !rowIDs.isEmpty else { return nil }
        let index = layout.rowIndex(at: time)
        guard rowIDs.indices.contains(index), let frame = frames[rowIDs[index]] else { return nil }
        let row = layout.rows[index]
        let progress = min(max((time - row.start) / max(row.end - row.start, 0.001), 0), 1)
        // The next row starts a spacing below this one. Its own frame isn't used, as it may not be laid out yet.
        let step = frame.height + spacing
        return max(frame.minY - margin - step * CGFloat(1 - progress), 0)
    }
}
