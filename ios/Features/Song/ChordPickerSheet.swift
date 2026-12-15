import SwiftUI

/// Opened by pressing and holding a chord name above the tab (US-11): pick the right chord. The chord line shows it at
/// once, and the chord counts as checked by the user.
struct ChordPickerSheet: View {
    let player: SongPlayer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            Group {
                if let chord = player.editingChord {
                    form(chord: chord)
                } else {
                    Color.clear.onAppear { dismiss() }
                }
            }
            .navigationTitle("Change chord")
            .navigationBarTitleDisplayMode(.inline)
            .opaqueNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("chord-picker-cancel")
                }
            }
        }
        .sheetDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func form(chord: TabChord) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                summary(chord: chord)
                if chord.isUnsure { unsure }
                options(String(localized: "Major"), names: ChordNames.major, chord: chord)
                options(String(localized: "Minor"), names: ChordNames.minor, chord: chord)
            }
            .padding(20)
        }
        .foregroundStyle(ColorToken.text.color)
        .background(ColorToken.background.color.ignoresSafeArea())
    }

    private func summary(chord: TabChord) -> some View {
        HStack(spacing: 14) {
            Text(chord.name)
                .font(.system(size: 20, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .frame(minWidth: 52, minHeight: 52)
                .padding(.horizontal, 4)
                .background(ReadableColor.primaryFill.color, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Now: \(chord.name)")
                    .amphionType(.subheading)
                    .accessibilityLabel("Now: \(TabLayout.spoken(chord: chord.name))")
                    .accessibilityIdentifier("chord-picker-summary")
                Text(position(of: chord))
                    .amphionType(.body)
                    .foregroundStyle(ColorToken.muted.color)
            }
        }
    }

    private var unsure: some View {
        HStack(alignment: .top, spacing: 10) {
            UnsureBadge()
            Text("Amphion isn't sure about this chord. Check it by ear.")
                .amphionType(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(ColorToken.border.color))
    }

    private func options(_ title: String, names: [String], chord: TabChord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).amphionType(.label).accessibilityAddTraits(.isHeader)
            // Fewer, wider buttons at the accessibility text sizes, so no chord name is cut off.
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: typeSize.isAccessibilitySize ? 3 : 6),
                spacing: 6
            ) {
                ForEach(names, id: \.self) { name in
                    let selected = name == chord.name
                    Button {
                        player.renameChord(chord.id, to: name)
                        dismiss()
                    } label: {
                        Text(name)
                            .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(selected ? Color.white : ColorToken.text.color)
                            .background(
                                selected ? ReadableColor.primaryFill.color : ColorToken.surface.color,
                                in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
                    }
                    .accessibilityLabel(TabLayout.spoken(chord: name))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("chord-option-\(name)")
                }
            }
        }
    }

    private func position(of chord: TabChord) -> String {
        player.layout.bar(at: chord.startTime).number.map { String(localized: "Bar \($0)") }
            ?? String(localized: "Before the first bar")
    }
}
