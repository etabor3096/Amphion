import SwiftUI

/// A Ready song: its header and its tab (US-07).
struct SongScreen: View {
    let song: Song
    let data: TabData

    @State private var instrument: Instrument

    init(song: Song, data: TabData) {
        self.song = song
        self.data = data
        let saved = UserDefaults.standard.string(forKey: Instrument.defaultStorageKey)
        _instrument = State(initialValue: saved.flatMap(Instrument.init) ?? .guitar)
    }

    var body: some View {
        let layout = TabLayout(data: data, instrument: instrument)
        ScrollView {
            // Rows are made as they scroll into view, so a long song stays smooth.
            LazyVStack(alignment: .leading, spacing: 18) {
                SongHeader(song: song)
                SongDetailsView(details: SongDetail.all(for: data))
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(instrument.title) tab")
                        .amphionType(.subheading)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("tab-heading")
                    Picker("Instrument", selection: $instrument) {
                        ForEach(Instrument.allCases) { instrument in
                            Text(instrument.title).tag(instrument)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("instrument-picker")
                    if instrument == .guitar {
                        Text("Guitar means acoustic or electric.")
                            .amphionType(.caption)
                            .foregroundStyle(ColorToken.muted.color)
                    }
                    if layout.hasNotes {
                        Text("Each line is a string. Each number is the fret to press (0\u{00A0}=\u{00A0}open\u{00A0}string).")
                            .amphionType(.body)
                            .foregroundStyle(ColorToken.muted.color)
                    }
                }
                if layout.hasNotes {
                    ForEach(layout.rows) { row in
                        TabRowView(row: row, layout: layout, instrument: instrument, beatsPerBar: data.beatsPerBar)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(ColorToken.border.color))
                            // A row of one instrument is never reused for the other.
                            .id("\(instrument.rawValue)-\(row.id)")
                    }
                } else {
                    MissingPart(instrument: instrument)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .foregroundStyle(ColorToken.text.color)
        .background(ColorToken.background.color.ignoresSafeArea())
        .navigationTitle(song.title)
        .navigationBarTitleDisplayMode(.inline)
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
