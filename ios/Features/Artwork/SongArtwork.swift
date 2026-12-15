import SwiftUI

/// A song's square picture: the photo the user chose, or generated art until then (US-18, DD-13), so no card is ever
/// blank. The photo is fetched when the view appears and again whenever the song gets a new one.
struct SongArtwork: View {
    let song: Song
    let size: CGFloat
    /// Absent only in previews; then the song shows its generated art.
    @Environment(SongsModel.self) private var songs: SongsModel?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.18)
        ZStack {
            if let picture = songs?.picture(for: song) {
                // The user's own photo is worth naming; the generated art is only decoration.
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFill()
                    .accessibilityLabel("Song photo")
                    .accessibilityIdentifier("artwork-photo")
            } else {
                DefaultArtwork(variant: DefaultArtwork.variant(for: song.id))
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .task(id: song.artworkVersion) { await songs?.loadArtwork(for: song) }
    }
}

/// Generated abstract art (demo `.art-1` to `.art-4` in `demo/src/index.css`). Each song always gets the same one of the
/// four, picked from its ID. The colors are fixed, like a printed picture: they don't change with the appearance.
struct DefaultArtwork: View {
    static let variants = 4

    /// 0 to 3. A stable hash (FNV-1a) rather than `hashValue`, which changes on every launch.
    static func variant(for songID: String) -> Int {
        var hash: UInt32 = 2_166_136_261
        for byte in songID.utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return Int(hash % UInt32(variants))
    }

    let variant: Int

    var body: some View {
        GeometryReader { geometry in
            let side = geometry.size.width
            ZStack(alignment: .topLeading) {
                background
                shapes(side: side)
            }
            .frame(width: side, height: side, alignment: .topLeading)
            .clipped()
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var background: Color {
        switch variant {
        case 0: Palette.orange
        case 1: Palette.amber
        case 2: Palette.green
        default: Palette.charcoal
        }
    }

    /// The demo's three shapes per variant, placed by fractions of the side.
    @ViewBuilder
    private func shapes(side: CGFloat) -> some View {
        switch variant {
        case 0:
            piece(Circle(), Palette.cream, side, x: 0.44, y: -0.18, width: 0.68, height: 0.68)
            piece(Rectangle(), Palette.cream, side, x: 0.27, y: 0.38, width: 0.11, height: 0.82, angle: 28)
            piece(Circle(), Palette.ink, side, x: 0.14, y: 0.76, width: 0.10, height: 0.10)
        case 1:
            ForEach(Array(zip([0.12, 0.42, 0.72], [Palette.ink, Palette.paper, Palette.orange]).enumerated()), id: \.offset) {
                _, stripe in
                piece(Capsule(), stripe.1, side, x: 0.08, y: stripe.0, width: 0.86, height: 0.17, angle: -24)
            }
        case 2:
            Circle()
                .strokeBorder(Palette.amber, lineWidth: side * 0.11)
                .frame(width: side * 0.72, height: side * 0.72)
                .offset(x: side * 0.14, y: side * 0.14)
            piece(Circle(), Palette.paper, side, x: 0.35, y: 0.35, width: 0.30, height: 0.30)
            piece(Rectangle(), Palette.ink, side, x: 0.46, y: 0.24, width: 0.08, height: 0.52)
        default:
            piece(Rectangle(), Palette.orange, side, x: -0.22, y: -0.16, width: 0.72, height: 0.72, angle: 18)
            piece(Circle(), Palette.amber, side, x: 0.53, y: 0.52, width: 0.72, height: 0.72)
            piece(Rectangle(), Palette.paper, side, x: 0.48, y: 0.17, width: 0.12, height: 0.70, angle: 42)
        }
    }

    private func piece<S: Shape>(
        _ shape: S, _ color: Color, _ side: CGFloat, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat,
        angle: Double = 0
    ) -> some View {
        shape
            .fill(color)
            .frame(width: side * width, height: side * height)
            .rotationEffect(.degrees(angle))
            .offset(x: side * x, y: side * y)
    }

    private enum Palette {
        static let orange = Color(red: 0xE8 / 255, green: 0x62 / 255, blue: 0x1A / 255)
        static let amber = Color(red: 0xF2 / 255, green: 0xA6 / 255, blue: 0x5A / 255)
        static let green = Color(red: 0x2E / 255, green: 0x7D / 255, blue: 0x5B / 255)
        static let charcoal = Color(red: 0x26 / 255, green: 0x23 / 255, blue: 0x1F / 255)
        static let cream = Color(red: 0xFF / 255, green: 0xF4 / 255, blue: 0xE8 / 255)
        static let paper = Color(red: 0xFF / 255, green: 0xFD / 255, blue: 0xF8 / 255)
        static let ink = Color(red: 0x19 / 255, green: 0x17 / 255, blue: 0x14 / 255)
    }
}

#Preview {
    HStack {
        ForEach(0..<DefaultArtwork.variants, id: \.self) { variant in
            DefaultArtwork(variant: variant).frame(width: 76, height: 76).clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }
}
