import SwiftUI

/// A Ready song: its header and its tab (US-07).
struct SongScreen: View {
    let song: Song
    let data: TabData

    private let instrument = Instrument.guitar

    var body: some View {
        let layout = TabLayout(data: data, instrument: instrument)
        ScrollView {
            // Rows are made as they scroll into view, so a long song stays smooth.
            LazyVStack(alignment: .leading, spacing: 18) {
                SongHeader(song: song)
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(instrument.title) tab")
                        .amphionType(.subheading)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("tab-heading")
                    Text("Each line is a string. Each number is the fret to press (0\u{00A0}=\u{00A0}open\u{00A0}string).")
                        .amphionType(.body)
                        .foregroundStyle(ColorToken.muted.color)
                }
                ForEach(layout.rows) { row in
                    TabRowView(row: row, layout: layout, instrument: instrument, beatsPerBar: data.beatsPerBar)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(ColorToken.border.color))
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
