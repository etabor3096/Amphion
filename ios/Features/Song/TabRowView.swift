import SwiftUI

/// One row of the tab: bar numbers and chord names on top, then one line per string with fret numbers at their times.
struct TabRowView: View {
    let row: TabRow
    let layout: TabLayout
    let instrument: Instrument
    let beatsPerBar: Int?

    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1

    /// Larger text makes the rows taller, but only so far: a row still has to fit its two bars across the screen.
    private var factor: CGFloat { min(scale, 1.5) }
    private var stringSpacing: CGFloat { 24 * factor }
    private var header: CGFloat { 38 * factor }
    private var labelWidth: CGFloat { 22 * factor }
    private var height: CGFloat { header + stringSpacing * CGFloat(instrument.stringLabels.count) }

    var body: some View {
        Canvas { context, size in
            draw(in: context, size: size)
        }
        .frame(height: height)
        .accessibilityChildren {
            // VoiceOver reads the tab bar by bar (RC-12).
            HStack(spacing: 0) {
                ForEach(row.bars.indices, id: \.self) { index in
                    Rectangle().accessibilityLabel(
                        layout.spokenText(for: row.bars[index], in: row, instrument: instrument, beatsPerBar: beatsPerBar)
                    )
                }
            }
        }
        .accessibilityIdentifier("tab-row-\(row.id)")
    }

    private func draw(in context: GraphicsContext, size: CGSize) {
        let width = size.width - labelWidth
        func position(_ x: Double) -> CGFloat { labelWidth + width * x }
        func stringY(_ string: Int) -> CGFloat { header + stringSpacing * (CGFloat(string) - 0.5) }

        let muted = ColorToken.muted.color
        let ink = ColorToken.text.color
        let line = ColorToken.primary.color.opacity(0.45)
        let top = stringY(1)
        let bottom = stringY(instrument.stringLabels.count)

        for (index, label) in instrument.stringLabels.enumerated() {
            let y = stringY(index + 1)
            context.draw(
                Text(label).font(.system(size: 13 * factor, weight: .semibold, design: .monospaced))
                    .foregroundStyle(ColorToken.primary.color),
                at: CGPoint(x: labelWidth / 2 - 2, y: y)
            )
            var path = Path()
            path.move(to: CGPoint(x: labelWidth, y: y))
            path.addLine(to: CGPoint(x: position(Double(row.bars.count) / Double(layout.barsPerRow)), y: y))
            context.stroke(path, with: .color(line), lineWidth: 1)
        }

        for offset in 0...row.bars.count {
            var path = Path()
            // Kept just inside the canvas, so the closing line is not cut in half.
            let x = min(position(Double(offset) / Double(layout.barsPerRow)), size.width - 1)
            path.move(to: CGPoint(x: x, y: top))
            path.addLine(to: CGPoint(x: x, y: bottom))
            context.stroke(path, with: .color(ColorToken.primary.color.opacity(0.8)), lineWidth: 1)
        }

        for (offset, bar) in row.bars.enumerated() {
            guard let number = bar.number else { continue }
            context.draw(
                Text("\(number)").font(.system(size: 11 * factor, weight: .semibold)).foregroundStyle(muted),
                at: CGPoint(x: position(Double(offset) / Double(layout.barsPerRow)) + 4, y: 7 * factor),
                anchor: .leading
            )
        }

        for chord in row.chords {
            context.draw(
                Text(chord.name).font(.system(size: 13 * factor, weight: .bold, design: .monospaced))
                    .foregroundStyle(ink),
                at: CGPoint(x: position(layout.x(of: chord.startTime, in: row)), y: 24 * factor),
                anchor: .center
            )
        }

        for column in row.columns {
            let x = position(layout.x(of: column.time, in: row))
            for note in column.notes {
                guard let string = note.string, let fret = note.fret else { continue }
                let text = context.resolve(
                    Text("\(fret)").font(.system(size: 14 * factor, weight: .medium, design: .monospaced))
                        .foregroundStyle(ink)
                )
                let textSize = text.measure(in: size)
                let center = CGPoint(x: x, y: stringY(string))
                // Clears the string line behind the number.
                context.fill(
                    Path(
                        CGRect(
                            x: center.x - textSize.width / 2 - 2, y: center.y - textSize.height / 2,
                            width: textSize.width + 4, height: textSize.height
                        )
                    ),
                    with: .color(ColorToken.surface.color)
                )
                context.draw(text, at: center)
            }
        }
    }
}
