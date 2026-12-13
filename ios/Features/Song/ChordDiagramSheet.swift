import SwiftUI

/// Opened by tapping a chord name above the tab (US-08, P5-10, demo `12-chord-popover`): the chord's finger diagram,
/// Play from here, and Change chord. Guitar shows the chord shape; bass shows where the chord's root note is.
struct ChordDiagramSheet: View {
    let player: SongPlayer
    /// Called when the user picks Change chord; the Song screen opens the picker once this sheet is gone.
    let onChangeChord: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if let chord = player.viewingChord {
                content(chord: chord)
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .sheetDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func content(chord: TabChord) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(chord.name)
                            .amphionType(.heading)
                            .accessibilityLabel(ChordShapes.spokenName(chord.name))
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("chord-diagram-title")
                        Text(ChordShapes.spokenName(chord.name))
                            .amphionType(.body)
                            .foregroundStyle(ColorToken.muted.color)
                            .accessibilityHidden(true)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .foregroundStyle(ColorToken.muted.color)
                    .accessibilityLabel("Close chord")
                    .accessibilityIdentifier("chord-diagram-close")
                }
                if chord.isUnsure {
                    Label("Amphion isn't sure about this chord. Check it by ear.", systemImage: "questionmark.circle.fill")
                        .amphionType(.body)
                        .foregroundStyle(ColorToken.text.color)
                }
                VStack(spacing: 8) {
                    if let diagram = ChordShapes.diagram(for: chord.name, instrument: player.instrument) {
                        ChordDiagramView(diagram: diagram, instrument: player.instrument)
                        fingering(diagram)
                    } else {
                        Text("No diagram for \(chord.name) yet.")
                            .amphionType(.body)
                            .accessibilityIdentifier("chord-diagram-missing")
                    }
                    Text(player.instrument == .guitar ? "Guitar shape" : "Bass note for this chord")
                        .amphionType(.caption)
                        .foregroundStyle(ColorToken.muted.color)
                }
                .frame(maxWidth: .infinity)
                // Side by side, or one above the other at the accessibility text sizes.
                let buttons = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                buttons {
                    if player.audio == .ready {
                        Button("Play from here") {
                            player.jump(to: chord.startTime)
                            dismiss()
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("chord-play-from-here")
                    }
                    Button("Change chord") {
                        onChangeChord(chord.id)
                        dismiss()
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("chord-change")
                }
            }
            .padding(24)
        }
        .foregroundStyle(ColorToken.text.color)
        .background(ColorToken.background.color.ignoresSafeArea())
    }

    /// The shape written out a string at a time, so it doesn't rely on the drawing (RC-12).
    @ViewBuilder
    private func fingering(_ diagram: ChordShapes.Diagram) -> some View {
        if !diagram.fingering.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(diagram.fingering, id: \.self) { line in
                    Text(line)
                }
            }
            .amphionType(.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("chord-fingering")
        }
    }
}

/// The diagram itself: strings run left to right from the lowest-pitched string, frets top to bottom.
struct ChordDiagramView: View {
    let diagram: ChordShapes.Diagram
    let instrument: Instrument

    private let fretGap: CGFloat = 30
    private let stringGap: CGFloat = 26
    private let top: CGFloat = 30
    private let side: CGFloat = 30

    var body: some View {
        let strings = diagram.frets.count
        let width = side * 2 + stringGap * CGFloat(strings - 1)
        let height = top + fretGap * CGFloat(ChordShapes.fretsShown) + 8
        Canvas { context, _ in
            let ink = ColorToken.text.color
            let dot = ColorToken.primary.color
            let right = side + stringGap * CGFloat(strings - 1)
            if diagram.firstFret == 1 {
                context.fill(Path(CGRect(x: side - 1, y: top - 4, width: right - side + 2, height: 4)), with: .color(ink))
            } else {
                context.draw(
                    Text("\(diagram.firstFret)fr").font(.system(size: 12, weight: .semibold)).foregroundStyle(ink),
                    at: CGPoint(x: side / 2 - 2, y: top + fretGap / 2))
            }
            for fret in 0...ChordShapes.fretsShown {
                var path = Path()
                let y = top + fretGap * CGFloat(fret)
                path.move(to: CGPoint(x: side, y: y))
                path.addLine(to: CGPoint(x: right, y: y))
                context.stroke(path, with: .color(ink.opacity(0.6)), lineWidth: 1)
            }
            for (index, fret) in diagram.frets.enumerated() {
                let x = side + stringGap * CGFloat(index)
                var path = Path()
                path.move(to: CGPoint(x: x, y: top))
                path.addLine(to: CGPoint(x: x, y: top + fretGap * CGFloat(ChordShapes.fretsShown)))
                context.stroke(path, with: .color(ink.opacity(0.6)), lineWidth: 1)
                switch fret {
                case nil where instrument == .guitar:
                    context.draw(
                        Text("×").font(.system(size: 15, weight: .semibold)).foregroundStyle(ink),
                        at: CGPoint(x: x, y: top - 14))
                case 0?:
                    let ring = CGRect(x: x - 5, y: top - 19, width: 10, height: 10)
                    context.stroke(Path(ellipseIn: ring), with: .color(instrument == .bass ? dot : ink), lineWidth: 1.5)
                case let fret? where fret > 0:
                    let row = CGFloat(fret - diagram.firstFret) + 0.5
                    let circle = CGRect(x: x - 8, y: top + fretGap * row - 8, width: 16, height: 16)
                    context.fill(Path(ellipseIn: circle), with: .color(dot))
                default:
                    break
                }
            }
        }
        .frame(width: width, height: height)
        .accessibilityElement()
        .accessibilityLabel(diagram.description)
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("chord-diagram")
    }
}
