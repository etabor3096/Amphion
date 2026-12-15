import SwiftUI

/// A Ready song: its header and details, and its tab with synced playback (US-07, US-12).
struct SongScreen: View {
    @State private var player: SongPlayer
    /// The chord whose picker opens once its diagram sheet has closed (Change chord in the diagram).
    @State private var pickAfterDiagram: String?
    @ScaledMetric(relativeTo: .subheadline) private var textScale: CGFloat = 1
    @AppStorage(UnsureExplainer.storageKey) private var explainerDismissed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Where each laid-out tab row sits, for the playhead follower.
    @State private var rowFrames: [String: CGRect] = [:]
    /// True while an animated scroll brings the playhead back into view; the follower waits for it to finish.
    @State private var catchingUp = false
    /// Which catch-up scroll is the latest, so an earlier one finishing doesn't end it.
    @State private var catchUp = 0
    private static let rowSpacing: CGFloat = 18

    init(song: Song, editor: TabEditor) {
        let saved = UserDefaults.standard.string(forKey: Instrument.defaultStorageKey)
        _player = State(
            initialValue: SongPlayer(song: song, editor: editor, instrument: saved.flatMap(Instrument.init) ?? .guitar))
    }

    var body: some View {
        ScrollViewReader { scroll in
            tab(scroll: scroll)
                .onUserScroll { if player.isPlaying { player.followPaused = true } }
                // Reduce Motion moves the tab a row at a time; otherwise `PlayheadFollower` moves it with the song.
                .onChange(of: player.activeRow) { if reduceMotion { follow(scroll) } }
                // A tap to jump or a loop starting over brings the playhead back with one scroll.
                .onChange(of: player.leaps) { follow(scroll) }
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
        .opaqueNavigationBar()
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

    private func tab(scroll: ScrollViewProxy) -> some View {
        let layout = player.layout
        let geometry = TabRowGeometry(layout: layout, instrument: player.instrument, textScale: textScale)
        return ScrollView {
            // Rows are made as they scroll into view, so a long song stays smooth.
            LazyVStack(alignment: .leading, spacing: Self.rowSpacing) {
                SongHeader(song: player.song)
                SongDetailsView(details: SongDetail.all(for: player.data))
                tabHeading(hasNotes: layout.hasNotes)
                if typeSize.isAccessibilitySize, player.audio == .unavailable {
                    // At the accessibility text sizes the message is here rather than in the practice bar.
                    PracticeBar.noAudio
                }
                explainer
                if layout.hasNotes {
                    ForEach(layout.rows) { row in
                        card(for: row, geometry: geometry)
                    }
                } else {
                    MissingPart(instrument: player.instrument)
                }
            }
            .coordinateSpace(.named(Self.tabSpace))
            .onPreferenceChange(RowFramesKey.self) { frames in
                let merged = rowFrames.merging(frames) { $1 }
                if merged != rowFrames { rowFrames = merged }
            }
            .background {
                PlayheadFollower(
                    player: player, rowIDs: layout.rows.map { rowID($0.id) }, frames: rowFrames,
                    rowSpacing: Self.rowSpacing,
                    isFollowing: player.isPlaying && !player.followPaused && !catchingUp && !reduceMotion,
                    scroll: scroll)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
    }

    private static let tabSpace = "tab-content"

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
            .background {
                GeometryReader { proxy in
                    let onScreen = proxy.bounds(of: .scrollView)?.intersects(CGRect(origin: .zero, size: proxy.size))
                    Color.clear.preference(
                        key: RowFramesKey.self,
                        value: onScreen == true ? [rowID(row.id): proxy.frame(in: .named(Self.tabSpace))] : [:])
                }
            }
            // A row of one instrument is never reused for the other.
            .id(rowID(row.id))
    }

    /// What "?" means, while the tab shown or its chord names have one, until the user closes it (US-10).
    @ViewBuilder
    private var explainer: some View {
        let notes = player.instrument.tab(in: player.data)?.notes.contains(where: \.isUnsure) ?? false
        let chords = player.layout.hasNotes && player.data.chords.contains(where: \.isUnsure)
        if !explainerDismissed, notes || chords {
            UnsureExplainer(thing: UnsureExplainer.thing(notes: notes, chords: chords)) {
                withAnimation { explainerDismissed = true }
            }
        }
    }

    @ViewBuilder
    private var backToPlayhead: some View {
        if player.followPaused, player.isPlaying {
            Button("Back to playhead") { player.followPaused = false }
                .amphionType(.label)
                .foregroundStyle(Color.white)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(ReadableColor.primaryFill.color, in: Capsule())
                .padding(.bottom, 12)
                .accessibilityIdentifier("back-to-playhead")
        }
    }

    private func rowID(_ row: Int) -> String {
        "\(player.instrument.rawValue)-\(row)"
    }

    /// Brings the playhead into the upper part of the screen while the song plays. From there `PlayheadFollower` keeps
    /// it there as the song moves.
    private func follow(_ scroll: ScrollViewProxy) {
        guard player.isPlaying, !player.followPaused else { return }
        scrollToPlayhead(scroll)
    }

    /// One scroll to where the playhead is: to its marker when its row has been laid out, otherwise to its row. With
    /// Reduce Motion it moves without animating.
    private func scrollToPlayhead(_ scroll: ScrollViewProxy, retry: Bool = true) {
        guard player.layout.hasNotes else { return }
        let id = rowID(player.activeRow)
        let target = rowFrames[id] == nil ? id : PlayheadFollower.markerID
        if reduceMotion {
            scroll.scrollTo(target, anchor: PlayheadFollower.anchor)
            return
        }
        catchingUp = true
        catchUp += 1
        let this = catchUp
        withAnimation(.easeInOut(duration: 0.35)) {
            scroll.scrollTo(target, anchor: PlayheadFollower.anchor)
        } completion: {
            guard this == catchUp else { return }
            catchingUp = false
            // A row far away is laid out once scrolled to; one more scroll puts it where the follower keeps it.
            if target != PlayheadFollower.markerID, retry { scrollToPlayhead(scroll, retry: false) }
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
        // Off reads as muted text rather than faded orange, so the word stays readable (RC-12).
        .foregroundStyle(player.canUndo ? ReadableColor.primary.color : ColorToken.muted.color)
        .disabled(!player.canUndo)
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
                Text(
                    """
                    A tab shows where to play each note. Each line is a string. Each number is the fret to press \
                    (0\u{00A0}=\u{00A0}open\u{00A0}string).
                    """)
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
