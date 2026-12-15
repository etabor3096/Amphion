import SwiftUI

/// Edit details, from a song's More menu (US-03, demo `EditSongDialog`): the song name is required and the artist
/// optional (DD-12). Save is off until the name is filled in.
struct EditDetailsSheet: View {
    let song: Song
    let onSave: (SongDetailsEdit) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var artist: String
    @FocusState private var focused: Field?

    private enum Field { case title, artist }

    init(song: Song, onSave: @escaping (SongDetailsEdit) -> Void) {
        self.song = song
        self.onSave = onSave
        _title = State(initialValue: song.title)
        _artist = State(initialValue: song.artist ?? "")
    }

    private var details: SongDetailsEdit? { SongDetailsEdit(title: title, artist: artist) }

    private var tooLong: Bool {
        [title, artist].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).count > SongDetailsEdit.maxLength }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Choose a name you'll recognize later.")
                        .amphionType(.body)
                        .foregroundStyle(ColorToken.muted.color)
                    field(
                        String(localized: "Song name"), note: nil, text: $title, prompt: String(localized: "Song name"),
                        focus: .title, id: "edit-song-name")
                    field(
                        String(localized: "Artist"), note: String(localized: "Optional"), text: $artist,
                        prompt: String(localized: "Artist name"), focus: .artist, id: "edit-artist-name")
                    if tooLong {
                        Text("Names can be up to \(SongDetailsEdit.maxLength) characters.")
                            .amphionType(.caption)
                            .foregroundStyle(ReadableColor.error.color)
                            .accessibilityIdentifier("edit-details-too-long")
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .foregroundStyle(ColorToken.text.color)
            .background(ColorToken.background.color.ignoresSafeArea())
            .navigationTitle("Edit details")
            .navigationBarTitleDisplayMode(.inline)
            .opaqueNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("edit-details-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let details else { return }
                        onSave(details)
                        dismiss()
                    }
                    .disabled(details == nil)
                    .accessibilityIdentifier("edit-details-save")
                }
            }
        }
        .sheetDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func field(
        _ label: String, note: String?, text: Binding<String>, prompt: String, focus: Field, id: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(label).amphionType(.label)
                if let note {
                    Text(note.uppercased())
                        .amphionType(.caption)
                        .foregroundStyle(ColorToken.muted.color)
                }
            }
            .accessibilityHidden(true)
            TextField(prompt, text: text)
                .amphionType(.bodyLarge)
                .focused($focused, equals: focus)
                .submitLabel(focus == .title ? .next : .done)
                .onSubmit { focused = focus == .title ? .artist : nil }
                .textInputAutocapitalization(.words)
                .padding(14)
                .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
                .contentShape(Rectangle())
                .onTapGesture { focused = focus }
                .accessibilityLabel(note.map { "\(label), \($0.lowercased())" } ?? label)
                .accessibilityIdentifier(id)
        }
    }
}
