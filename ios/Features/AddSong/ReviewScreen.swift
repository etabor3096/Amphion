import SwiftUI

/// The step after recording or importing: listen once more, name the song, and send it on (SDD 6.1, DD-12, US-16).
/// Amphion never guesses the song or artist from the audio, so both are typed here.
struct ReviewScreen: View {
    let audio: StoredAudio
    let isRecording: Bool
    /// The user's folders (P7-03). With none, the folder choice isn't shown.
    let folders: [SongFolder]
    let onSubmit: (SongDraft) -> Void
    /// Cancel. The caller removes the audio.
    let onCancel: () -> Void

    @State private var player = RecordingPlayer()
    @State private var name: String
    @State private var confirmsDiscard = false
    @State private var artist = ""
    @State private var folderID: String?
    @FocusState private var focused: Field?

    private enum Field { case name, artist }

    init(
        audio: StoredAudio, suggestedName: String, isRecording: Bool, folders: [SongFolder],
        onSubmit: @escaping (SongDraft) -> Void, onCancel: @escaping () -> Void
    ) {
        self.audio = audio
        self.isRecording = isRecording
        self.folders = folders
        self.onSubmit = onSubmit
        self.onCancel = onCancel
        _name = State(initialValue: suggestedName)
    }

    private var draft: SongDraft? {
        SongDraft(audio: audio, name: name, artist: artist, folderID: folderID)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    Text("REVIEW")
                        .amphionType(.label)
                        .tracking(2)
                        .foregroundStyle(ReadableColor.primary.color)
                    Text("Ready to make your tab?")
                        .amphionType(.heading)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("review-heading")
                    Text("Listen once more, then give your song a name you'll recognize.")
                        .amphionType(.bodyLarge)
                        .foregroundStyle(ColorToken.muted.color)
                        .multilineTextAlignment(.center)
                }
                ReplayCard(audio: audio, player: player)
                field(
                    String(localized: "Song name"), note: nil, text: $name,
                    prompt: String(localized: "e.g., Sunday morning idea"), focus: .name)
                    .accessibilityIdentifier("song-name")
                field(
                    String(localized: "Artist"), note: String(localized: "Optional"), text: $artist,
                    prompt: String(localized: "Artist name"), focus: .artist)
                    .accessibilityIdentifier("artist-name")
                if !folders.isEmpty { folderPicker }
                Button("Make Tab") {
                    if let draft {
                        player.stop()
                        onSubmit(draft)
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(draft == nil)
                .accessibilityIdentifier("make-tab")
                Button("Cancel") {
                    player.stop()
                    if isRecording {
                        confirmsDiscard = true
                    } else {
                        onCancel()
                    }
                }
                .buttonStyle(QuietButtonStyle())
                .accessibilityIdentifier("cancel-review")
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(ColorToken.text.color)
        .background(ColorToken.background.color.ignoresSafeArea())
        .onDisappear { player.stop() }
        .confirmationDialog("Discard this recording?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { onCancel() }
            Button("Keep recording", role: .cancel) {}
        }
    }

    private func field(
        _ title: String, note: String?, text: Binding<String>, prompt: String, focus: Field
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).amphionType(.label)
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
                .submitLabel(focus == .name ? .next : .done)
                .onSubmit { focused = focus == .name ? .artist : nil }
                .textInputAutocapitalization(.words)
                .padding(14)
                .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
                // The box is bigger than the text inside it, so a tap anywhere on it starts typing.
                .contentShape(Rectangle())
                .onTapGesture { focused = focus }
                .accessibilityLabel(note.map { "\(title), \($0.lowercased())" } ?? title)
        }
    }

    private var folderPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Folder").amphionType(.label)
                Text("OPTIONAL").amphionType(.caption).foregroundStyle(ColorToken.muted.color)
            }
            Picker("Folder", selection: $folderID) {
                Text("No folder").tag(String?.none)
                ForEach(folders) { folder in
                    Text(folder.name).tag(Optional(folder.id))
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("folder-picker")
        }
    }
}
