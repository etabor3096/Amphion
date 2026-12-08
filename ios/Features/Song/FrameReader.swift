import SwiftUI

/// Calls `onFrame` once per screen refresh while `isRunning`: the hook synced views use to read the song clock. It keeps
/// no time of its own (rule A1).
struct FrameReader: View {
    let isRunning: Bool
    let onFrame: () -> Void

    var body: some View {
        TimelineView(.animation(paused: !isRunning)) { context in
            Color.clear.onChange(of: context.date) { onFrame() }
        }
        .accessibilityHidden(true)
    }
}
