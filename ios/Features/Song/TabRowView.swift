import SwiftUI

/// One row of the tab: bar numbers and chord names on top, then one line per string with fret numbers at their times.
struct TabRowView: View {
    let row: TabRow
    let beatsPerBar: Int?

    private var layout: TabLayout { geometry.layout }
    private var instrument: Instrument { geometry.instrument }

    let geometry: TabRowGeometry
    /// Called with a song time when the user taps a note or bar.
    var onJump: (Double) -> Void = { _ in }
    /// Called with a chord's ID when VoiceOver asks to change it (US-11).
    var onChangeChord: (String) -> Void = { _ in }
    /// Called with a chord's ID when the user taps its name, or VoiceOver asks for its diagram (US-08).
    var onShowChord: (String) -> Void = { _ in }
    /// Called when the user presses and holds on a chord name, a note, or an empty spot of a string (US-11).
    var onHold: (HoldTarget) -> Void = { _ in }

    enum HoldTarget: Equatable {
        case chord(id: String)
        case note(id: String)
        case empty(string: Int, time: Double)
    }

    var body: some View {
        Canvas { context, size in
            draw(in: context, size: size)
        }
        .frame(height: geometry.height)
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { proxy in
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        // A hold that ends where it started. Moving first lets the tab scroll instead. The hold comes
                        // first and a tap counts only if it fails: a tap has no time limit, so on its own it also fired
                        // at the end of a hold and started the song under the chord picker.
                        LongPressGesture(minimumDuration: 0.45)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .onEnded { value in
                                guard case .second(true, let drag?) = value,
                                    hypot(drag.translation.width, drag.translation.height) < 12,
                                    let target = holdTarget(at: drag.startLocation, width: proxy.size.width)
                                else { return }
                                onHold(target)
                            }
                            .exclusively(
                                before: SpatialTapGesture().onEnded { tap in
                                    // A tap on a chord name opens its diagram; anywhere else jumps there.
                                    if case .chord(let id)? = chordTarget(at: tap.location, width: proxy.size.width) {
                                        onShowChord(id)
                                    } else {
                                        tapped(at: tap.location.x, width: proxy.size.width)
                                    }
                                })
                    )
            }
        }
        .accessibilityChildren {
            // VoiceOver reads the tab bar by bar (RC-12): one element for each bar, where the bar is drawn. Activating
            // a bar plays from it, like a tap. What a press and hold does on the drawn tab is offered as actions.
            GeometryReader { proxy in
                let barWidth = max(proxy.size.width - geometry.labelWidth, 1) / CGFloat(layout.barsPerRow)
                HStack(spacing: 0) {
                    Color.clear.frame(width: geometry.labelWidth).accessibilityHidden(true)
                    ForEach(row.bars.indices, id: \.self) { index in
                        barElement(row.bars[index]).frame(width: barWidth)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .accessibilityIdentifier("tab-row-\(row.id)")
    }

    private func barElement(_ bar: TabBar) -> some View {
        Rectangle()
            .accessibilityLabel(
                layout.spokenText(for: bar, in: row, instrument: instrument, beatsPerBar: beatsPerBar))
            .accessibilityHint("Plays from this bar")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onJump(bar.start) }
            .accessibilityActions {
                ForEach(chords(in: bar)) { chord in
                    Button("Show chord \(TabLayout.spoken(chord: chord.name))") { onShowChord(chord.id) }
                    Button("Change chord \(TabLayout.spoken(chord: chord.name))") { onChangeChord(chord.id) }
                }
                ForEach(layout.spokenNotes(in: bar, of: row, instrument: instrument, beatsPerBar: beatsPerBar)) { note in
                    Button("Edit note: \(note.text)") { onHold(.note(id: note.id)) }
                }
                ForEach(freeStrings(at: bar), id: \.self) { string in
                    Button("Add a note on the \(instrument.stringNames[string - 1]) string at the start of this bar") {
                        onHold(.empty(string: string, time: bar.start))
                    }
                }
            }
    }

    /// The strings with no note sounding at the start of a bar, where a press and hold could add one.
    private func freeStrings(at bar: TabBar) -> [Int] {
        let notes = row.columns.flatMap(\.notes)
        return (1...instrument.stringLabels.count).filter { string in
            !notes.contains { note in
                note.string == string && note.startTime < bar.start + 0.05
                    && note.startTime + note.duration > bar.start
            }
        }
    }

    private func chords(in bar: TabBar) -> [TabChord] {
        row.chords.filter { $0.startTime >= bar.start && $0.startTime < bar.end }
    }

    /// The chord name under the finger; else the note under it, or the empty spot on the nearest string. `nil` above
    /// the strings away from a chord name.
    func holdTarget(at point: CGPoint, width: CGFloat) -> HoldTarget? {
        if point.y < geometry.stringY(1) - geometry.stringSpacing / 2 {
            return chordTarget(at: point, width: width)
        }
        let count = instrument.stringLabels.count
        let half = geometry.stringSpacing / 2
        guard point.x > geometry.labelWidth, point.y > geometry.stringY(1) - half,
            point.y < geometry.stringY(count) + half
        else { return nil }
        let string = min(max(Int(((point.y - geometry.header) / geometry.stringSpacing).rounded(.down)) + 1, 1), count)
        let near = row.columns
            .map { column in (column, abs(geometry.x(of: column.time, in: row, width: width) - point.x)) }
            .filter { $0.1 <= 16 }
            .sorted { $0.1 < $1.1 }
        for (column, _) in near {
            if let note = column.notes.first(where: { $0.string == string }) { return .note(id: note.id) }
        }
        let bars = width - geometry.labelWidth
        return .empty(string: string, time: layout.time(atX: Double((point.x - geometry.labelWidth) / bars), in: row))
    }

    /// The chord name under the finger, above the strings. A chord name is drawn centered on its time; a finger
    /// reaches about 22 points either side.
    func chordTarget(at point: CGPoint, width: CGFloat) -> HoldTarget? {
        guard point.y < geometry.stringY(1) - geometry.stringSpacing / 2 else { return nil }
        let nearest = row.chords
            .map { chord in (chord, abs(geometry.x(of: chord.startTime, in: row, width: width) - point.x)) }
            .min { $0.1 < $1.1 }
        guard let nearest, nearest.1 <= 22 else { return nil }
        return .chord(id: nearest.0.id)
    }

    private func tapped(at x: CGFloat, width: CGFloat) {
        let bars = width - geometry.labelWidth
        guard bars > 0 else { return }
        // A finger is about 14 points either side.
        onJump(layout.jumpTime(atX: Double((x - geometry.labelWidth) / bars), reach: Double(14 / bars), in: row))
    }

    private func draw(in context: GraphicsContext, size: CGSize) {
        let factor = geometry.factor
        let labelWidth = geometry.labelWidth
        func position(_ x: Double) -> CGFloat { geometry.x(fraction: x, width: size.width) }
        func stringY(_ string: Int) -> CGFloat { geometry.stringY(string) }

        let muted = ColorToken.muted.color
        let ink = ColorToken.text.color
        let line = ColorToken.primary.color.opacity(0.45)
        let top = stringY(1)
        let bottom = stringY(instrument.stringLabels.count)

        for (index, label) in instrument.stringLabels.enumerated() {
            let y = stringY(index + 1)
            context.draw(
                Text(label).font(.system(size: 13 * factor, weight: .semibold, design: .monospaced))
                    .foregroundStyle(ReadableColor.primary.color),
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

        // Drawn after everything else, so no fret number covers a "?".
        var unsure: [CGRect] = []

        for chord in row.chords {
            let text = context.resolve(
                Text(chord.name).font(.system(size: 13 * factor, weight: .bold, design: .monospaced))
                    .foregroundStyle(ink)
            )
            let center = CGPoint(x: position(layout.x(of: chord.startTime, in: row)), y: 24 * factor)
            context.draw(text, at: center, anchor: .center)
            if chord.isUnsure {
                let textSize = text.measure(in: size)
                unsure.append(
                    CGRect(
                        x: center.x - textSize.width / 2 - 4, y: center.y - textSize.height / 2 - 1,
                        width: textSize.width + 8, height: textSize.height + 2))
            }
        }

        for column in row.columns {
            let x = position(layout.x(of: column.time, in: row))
            for note in column.notes {
                guard let string = note.string, let fret = note.fret else { continue }
                let text = context.resolve(
                    Text("\(fret)").font(geometry.noteFont).foregroundStyle(ink)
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
                if note.isUnsure {
                    unsure.append(
                        CGRect(
                            x: center.x - textSize.width / 2 - 3, y: center.y - textSize.height / 2,
                            width: textSize.width + 6, height: textSize.height))
                }
            }
        }

        for box in unsure { drawUnsureMarker(around: box, in: context) }
    }

    /// The "?" marker on a note or chord name Amphion isn't sure about (US-10): a dotted outline and a "?" badge, so it
    /// never relies on color alone (RC-12). The note itself stays as it is: a flagged note is never hidden.
    private func drawUnsureMarker(around box: CGRect, in context: GraphicsContext) {
        let factor = geometry.factor
        context.stroke(
            Path(roundedRect: box, cornerRadius: 4 * factor), with: .color(ReadableColor.warning.color),
            style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
        let diameter = 13 * factor
        let badge = CGRect(
            x: box.maxX - diameter / 2 + 1, y: box.minY - diameter / 2 - 1, width: diameter, height: diameter)
        context.fill(Path(ellipseIn: badge.insetBy(dx: -1, dy: -1)), with: .color(ColorToken.surface.color))
        context.fill(Path(ellipseIn: badge), with: .color(ReadableColor.warningFill.color))
        context.draw(
            Text("?").font(.system(size: 9.5 * factor, weight: .heavy)).foregroundStyle(Color.white),
            at: CGPoint(x: badge.midX, y: badge.midY))
    }
}
