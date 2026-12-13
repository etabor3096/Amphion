import SwiftUI

/// The playhead and the notes sounding now, drawn over one row. Only the row the playhead is on redraws each refresh.
struct PlayheadView: View {
    let player: SongPlayer
    let row: TabRow
    let geometry: TabRowGeometry

    var body: some View {
        // `time` is read only on the active row, so the others are not redrawn as it changes.
        if player.hasStarted, player.activeRow == row.id {
            let time = player.time
            Canvas { context, size in
                let x = geometry.x(of: time, in: row, width: size.width)
                var line = Path()
                line.move(to: CGPoint(x: x, y: geometry.header - 6))
                line.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(line, with: .color(ColorToken.primary.color), lineWidth: 2)

                for (column, note) in SongPlayer.sounding(in: row, at: time) {
                    guard let string = note.string, let fret = note.fret else { continue }
                    let center = CGPoint(
                        x: geometry.x(of: column.time, in: row, width: size.width), y: geometry.stringY(string))
                    let radius = geometry.stringSpacing * 0.48
                    // A filled circle marks the note by shape as well as color (RC-12).
                    context.fill(
                        Path(
                            ellipseIn: CGRect(
                                x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                        with: .color(ReadableColor.primaryFill.color))
                    context.draw(
                        Text("\(fret)").font(geometry.noteFont).bold().foregroundStyle(.white), at: center)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
