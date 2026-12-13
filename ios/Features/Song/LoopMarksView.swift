import SwiftUI

/// The loop on one row: a tint over the bars being repeated, with A and B where it starts and ends.
struct LoopMarksView: View {
    let player: SongPlayer
    let row: TabRow
    let geometry: TabRowGeometry

    var body: some View {
        let loop = player.loop
        let pending = player.loopStart
        Canvas { context, size in
            func x(bar offset: Int) -> CGFloat {
                geometry.x(fraction: Double(offset) / Double(geometry.layout.barsPerRow), width: size.width)
            }
            func mark(_ letter: String, at x: CGFloat) {
                let box = CGRect(
                    x: min(max(x - 8, 0), size.width - 16), y: 0, width: 16, height: 15 * geometry.factor)
                context.fill(Path(roundedRect: box, cornerRadius: 4), with: .color(ReadableColor.primaryFill.color))
                context.draw(
                    Text(letter).font(.system(size: 10 * geometry.factor, weight: .bold)).foregroundStyle(.white),
                    at: CGPoint(x: box.midX, y: box.midY))
            }

            for (offset, bar) in row.bars.enumerated() {
                // A little inside the bar, so rounding never marks a neighbor.
                let middle = (bar.start + bar.end) / 2
                if let loop, loop.contains(middle) {
                    context.fill(
                        Path(
                            CGRect(
                                x: x(bar: offset), y: geometry.header - 4,
                                width: x(bar: offset + 1) - x(bar: offset),
                                height: size.height - geometry.header + 4)),
                        with: .color(ColorToken.primary.color.opacity(0.12)))
                    if abs(bar.start - loop.lowerBound) < 0.01 { mark("A", at: x(bar: offset) + 24) }
                    if abs(bar.end - loop.upperBound) < 0.01 { mark("B", at: x(bar: offset + 1) - 10) }
                }
                if pending == bar { mark("A", at: x(bar: offset) + 24) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
