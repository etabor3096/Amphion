import SwiftUI

/// Opened by pressing and holding a note (US-11): change its fret, move it to another string at the same pitch, or
/// delete it. Every change shows on the tab at once.
struct NoteEditorSheet: View {
    let player: SongPlayer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let note = player.editingNote, let string = note.string, let fret = note.fret {
                    form(note: note, string: string, fret: fret)
                } else {
                    // Deleted: the sheet closes.
                    Color.clear.onAppear { dismiss() }
                }
            }
            .navigationTitle("Edit note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("note-editor-done")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var edits: NoteEdits { NoteEdits(instrument: player.instrument) }

    private func form(note: TabNote, string: Int, fret: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                summary(note: note, string: string, fret: fret)
                if note.isUnsure { unsure(note: note) }
                fretStepper(note: note, fret: fret)
                moveOptions(note: note)
                Button("Delete note", role: .destructive) {
                    player.edit { edits, data in edits.delete(note.id, in: &data) }
                    dismiss()
                }
                .amphionType(.label)
                .foregroundStyle(ColorToken.error.color)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("delete-note")
            }
            .padding(20)
        }
        .foregroundStyle(ColorToken.text.color)
        .background(ColorToken.background.color.ignoresSafeArea())
    }

    private func summary(note: TabNote, string: Int, fret: Int) -> some View {
        HStack(spacing: 14) {
            Text("\(fret)")
                .font(.system(size: 22, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(ColorToken.primary.color, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("String: \(label(string))   Fret: \(fret)")
                    .amphionType(.subheading)
                    .accessibilityLabel("\(spoken(string)) string, fret \(fret)")
                    .accessibilityIdentifier("note-editor-summary")
                Text(position(of: note))
                    .amphionType(.body)
                    .foregroundStyle(ColorToken.muted.color)
            }
        }
    }

    private func unsure(note: TabNote) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("?")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(ColorToken.warning.color, in: Circle())
                .accessibilityHidden(true)
            Text("Amphion isn't sure about this note. Check it by ear.")
                .amphionType(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("It's right") {
                player.edit { edits, data in edits.confirm(note.id, in: &data) }
            }
            .amphionType(.label)
            .foregroundStyle(ColorToken.primary.color)
            .accessibilityIdentifier("confirm-note")
        }
        .padding(14)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(ColorToken.border.color))
    }

    private func fretStepper(note: TabNote, fret: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Fret").amphionType(.label).accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                stepButton("minus", label: String(localized: "One fret lower"), enabled: fret > 0, identifier: "fret-lower") {
                    player.edit { edits, data in edits.setFret(fret - 1, of: note.id, in: &data) }
                }
                Text("\(fret)")
                    .font(.system(size: 20, weight: .semibold, design: .monospaced))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Fret \(fret)")
                    .accessibilityIdentifier("fret-value")
                stepButton(
                    "plus", label: String(localized: "One fret higher"), enabled: fret < Instrument.maxFret, identifier: "fret-higher"
                ) {
                    player.edit { edits, data in edits.setFret(fret + 1, of: note.id, in: &data) }
                }
            }
            .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
        }
    }

    private func stepButton(
        _ symbol: String, label: String, enabled: Bool, identifier: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 56, height: 48)
                .contentShape(Rectangle())
        }
        .foregroundStyle(ColorToken.primary.color)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func moveOptions(note: TabNote) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Move to another string").amphionType(.label).accessibilityAddTraits(.isHeader)
            Text("Same note (\(Self.pitchName(note.pitch))), played somewhere else on the neck.")
                .amphionType(.body)
                .foregroundStyle(ColorToken.muted.color)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(edits.moveOptions(for: note, among: player.notes)) { option in
                    Button {
                        player.edit { edits, data in edits.move(note.id, toString: option.string, in: &data) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(label(option.string)) string").amphionType(.label)
                            Text(option.blocked?.reason ?? String(localized: "Fret \(option.fret)"))
                                .amphionType(.caption)
                                .foregroundStyle(ColorToken.muted.color)
                        }
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .padding(.horizontal, 12)
                        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
                    }
                    .foregroundStyle(ColorToken.text.color)
                    .disabled(option.blocked != nil)
                    .opacity(option.blocked == nil ? 1 : 0.5)
                    .accessibilityLabel(
                        option.blocked.map { String(localized: "\(spoken(option.string)) string: \($0.reason)") }
                            ?? String(localized: "Move to \(spoken(option.string)) string, fret \(option.fret)"))
                    .accessibilityIdentifier("move-to-string-\(option.string)")
                }
            }
        }
    }

    private func label(_ string: Int) -> String { player.instrument.stringLabels[string - 1] }
    private func spoken(_ string: Int) -> String { player.instrument.stringNames[string - 1] }

    private func position(of note: TabNote) -> String {
        let pitch = Self.pitchName(note.pitch)
        return player.layout.bar(at: note.startTime).number.map { String(localized: "Bar \($0) · note \(pitch)") }
            ?? String(localized: "note \(pitch)")
    }

    static func pitchName(_ pitch: Int) -> String {
        let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
        return "\(names[pitch % 12])\(pitch / 12 - 1)"
    }
}
