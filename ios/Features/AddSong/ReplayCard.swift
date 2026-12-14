import SwiftUI

/// Play and pause for a saved recording or imported file, with its length. Used by Record and Review.
struct ReplayCard: View {
    let audio: StoredAudio
    let player: RecordingPlayer

    var body: some View {
        HStack(spacing: 14) {
            Button {
                player.toggle(audio)
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(ReadableColor.primaryFill.color, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "Pause recording" : "Play recording")
            .accessibilityIdentifier("replay-button")
            VStack(alignment: .leading, spacing: 2) {
                Text(player.isPlaying ? "Playing" : "Play recording")
                    .amphionType(.label)
                Text(SongLength.text(audio.duration))
                    .amphionType(.notation)
                    .foregroundStyle(ColorToken.muted.color)
                    .accessibilityIdentifier("recording-length")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        .padding(16)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ColorToken.border.color))
    }
}
