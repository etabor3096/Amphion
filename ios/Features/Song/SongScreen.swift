import SwiftUI

/// A Ready song: its header and details, and its tab with synced playback (US-07, US-12).
struct SongScreen: View {
    @State private var player: SongPlayer
    /// The chord whose picker opens once its diagram sheet has closed (Change chord in the diagram).
    @State private var pickAfterDiagram: String?
    @ScaledMetric(relativeTo: .subheadline) private var textScale: CGFloat = 1

    init(song: Song, editor: TabEditor) {
        let saved = UserDefaults.standard.string(forKey: Instrument.defaultStorageKey)
        _player = State(
            initialValue: SongPlayer(song: song, editor: editor, instrument: saved.flatMap(Instrument.init) ?? .guitar))
    }

    var body: some View {
        ScrollViewReader { scroll in
            tab
                .onUserScroll { if player.isPlaying { player.followPaused = true } }
                .onChange(of: player.activeRow) { follow(scroll) }
                .onChange(of: player.followPaused) { follow(scroll) }
                .onChange(of: player.jumps) { scrollToPlayhead(scroll) }
                .onChange(of: player.isPlaying) {
                    player.tick()
                    follow(scroll)
                }
                .overlay(alignment: .bottom) { backToPlayhead }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { PracticeBar(player: player) }
        .background { FrameReader(isRunning: player.isPlaying, onFrame: player.tick) }
        .foregroundStyle(ColorToken.text.color)
        .background(ColorToken.background.color.ignoresSafeArea())
        .navigationTitle(player.song.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .keepsScreenAwake(player.isPlaying)
        .sheet(isPresented: Binding(
            get: { player.editingNoteID != nil },
            set: { if !$0 { player.editingNoteID = nil } }
        )) {
            NoteEditorSheet(player: player)
        }
        .sheet(isPresented: Binding(
            get: { player.editingChordID != nil },
            set: { if !$0 { player.editingChordID = nil } }
        )) {
            ChordPickerSheet(player: player)
        }
        .sheet(
            isPresented: Binding(
                get: { player.viewingChordID != nil },
                set: { if !$0 { player.viewingChordID = nil } }
            ),
            onDismiss: {
                // One sheet at a time: the picker opens after the diagram has gone.
                if let id = pickAfterDiagram {
                    pickAfterDiagram = nil
                    player.editingChordID = id
                }
            }
        ) {
            ChordDiagramSheet(player: player) { pickAfterDiagram = $0 }
        }
        .task { await player.load() }
        .onDisappear { player.close() }
    }

    private var tab: some View {
        let layout = player.layout
        let geometry = TabRowGeometry(layout: layout, instrument: player.instrument, textScale: textScale)
        return ScrollView {
            // Rows are made as they scroll into view, so a long song stays smooth.
            LazyVStack(alignment: .leading, spacing: 18) {
                SongHeader(song: player.song)
                SongDetailsView(details: SongDetail.all(for: player.data))
                tabHeading(hasNotes: layout.hasNotes)
                if layout.hasNotes {
                    ForEach(layout.rows) { row in
                        card(for: row, geometry: geometry)
                    }
                } else {
                    MissingPart(instrument: player.instrument)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
    }

    private func card(for row: TabRow, geometry: TabRowGeometry) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        return TabRowView(
            row: row, beatsPerBar: player.data.beatsPerBar, geometry: geometry,
            onJump: { player.jump(to: $0) },
            onChangeChord: { player.editingChordID = $0 },
            onShowChord: { player.viewingChordID = $0 },
            onHold: { target in
                switch target {
                case .note(let id): player.editingNoteID = id
                case .chord(let id): player.editingChordID = id
                case .empty(let string, let time): player.addNote(string: string, near: time)
                }
            }
        )
            .overlay { LoopMarksView(player: player, row: row, geometry: geometry) }
            .overlay { PlayheadView(player: player, row: row, geometry: geometry) }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(ColorToken.surface.color, in: shape)
            .overlay(shape.strokeBorder(ColorToken.border.color))
            // A row of one instrument is never reused for the other.
            .id(rowID(row.id))
    }

    @ViewBuilder
    private var backToPlayhead: some View {
        if player.followPaused, player.isPlaying {
            Button("Back to playhead") { player.followPaused = false }
                .amphionType(.label)
                .foregroundStyle(Color.white)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(ColorToken.primary.color, in: Capsule())
                .padding(.bottom, 12)
                .accessibilityIdentifier("back-to-playhead")
        }
    }

    private func rowID(_ row: Int) -> String {
        "\(player.instrument.rawValue)-\(row)"
    }

    /// Keeps the playhead's row in the upper part of the screen while the song plays.
    private func follow(_ scroll: ScrollViewProxy) {
        guard player.isPlaying, !player.followPaused else { return }
        scrollToPlayhead(scroll)
    }

    private func scrollToPlayhead(_ scroll: ScrollViewProxy) {
        guard player.layout.hasNotes else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            scroll.scrollTo(rowID(player.activeRow), anchor: UnitPoint(x: 0.5, y: 0.22))
        }
    }

    /// Takes back the newest edit to the tab or the chords, one at a time (US-11). Off until there is an edit.
    private var undoButton: some View {
        Button { player.undo() } label: {
            Label("Undo", systemImage: "arrow.uturn.backward")
                .amphionType(.label)
                .padding(.horizontal, 11)
                .frame(minHeight: 36)
                .background(ColorToken.primary.color.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10).strokeBorder(ColorToken.primary.color.opacity(0.28)))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(ColorToken.primary.color)
        .disabled(!player.canUndo)
        .opacity(player.canUndo ? 1 : 0.4)
        .accessibilityLabel("Undo last tab edit")
        .accessibilityIdentifier("undo-edit")
    }

    private func tabHeading(hasNotes: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(player.instrument.title) tab")
                    .amphionType(.subheading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("tab-heading")
                Spacer(minLength: 12)
                undoButton
            }
            Picker("Instrument", selection: $player.instrument) {
                ForEach(Instrument.allCases) { instrument in
                    Text(instrument.title).tag(instrument)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("instrument-picker")
            if player.instrument == .guitar {
                Text("Guitar means acoustic or electric.")
                    .amphionType(.caption)
                    .foregroundStyle(ColorToken.muted.color)
            }
            if hasNotes {
                Text("Each line is a string. Each number is the fret to press (0\u{00A0}=\u{00A0}open\u{00A0}string).")
                    .amphionType(.body)
                    .foregroundStyle(ColorToken.muted.color)
            }
        }
    }
}

extension View {
    /// Calls `action` when the user, not the app, scrolls.
    @ViewBuilder
    fileprivate func onUserScroll(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 18.0, *) {
            onScrollPhaseChange { _, phase in
                if phase == .interacting { action() }
            }
        } else {
            simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in action() })
        }
    }
}

/// A part that was not found says so instead of showing an empty tab (US-08).
private struct MissingPart: View {
    let instrument: Instrument

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "waveform.slash")
                .font(.system(size: 34))
                .foregroundStyle(ColorToken.muted.color)
                .accessibilityHidden(true)
            Text(instrument.missingPartTitle)
                .amphionType(.subheading)
                .accessibilityIdentifier("missing-part-title")
            Text(instrument.missingPartMessage)
                .amphionType(.body)
                .foregroundStyle(ColorToken.muted.color)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ColorToken.border.color))
    }
}

private struct SongHeader: View {
    let song: Song

    var body: some View {
        HStack(spacing: 14) {
            SongArtwork(size: 76)
            VStack(alignment: .leading, spacing: 4) {
                Text(song.title)
                    .amphionType(.heading)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("song-title")
                if let artist = song.artist {
                    Text(artist)
                        .amphionType(.bodyLarge)
                        .foregroundStyle(ColorToken.muted.color)
                }
            }
        }
    }
}

/// The default picture for a song, until the user chooses a photo (US-18).
struct SongArtwork: View {
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.18)
            .fill(ColorToken.primary.color)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}
