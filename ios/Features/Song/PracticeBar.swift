import SwiftUI

/// The controls pinned under the tab: play or pause, and where the song is.
struct PracticeBar: View {
    let player: SongPlayer

    var body: some View {
        HStack(spacing: 14) {
            Button {
                player.togglePlayback()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(ColorToken.primary.color, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(player.audio != .ready)
            .opacity(player.audio == .ready ? 1 : 0.5)
            .accessibilityLabel(player.isPlaying ? "Pause song" : "Play song")
            .accessibilityIdentifier("play-song")
            PlaybackPosition(player: player)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(ColorToken.surface.color.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { ColorToken.border.color.frame(height: 1) }
    }
}

/// Where the song is. Kept to itself so the time ticking over redraws only this.
private struct PlaybackPosition: View {
    let player: SongPlayer

    var body: some View {
        let elapsed = SongLength.clock(player.time)
        let total = SongLength.clock(player.data.duration)
        VStack(spacing: 2) {
            Slider(
                value: Binding(
                    get: { min(player.time, player.data.duration) },
                    set: { player.scrub(to: $0) }
                ),
                in: 0...max(player.data.duration, 0.1)
            ) { editing in
                editing ? player.beginScrub() : player.endScrub()
            }
            .tint(ColorToken.primary.color)
            .disabled(player.audio != .ready)
            .accessibilityLabel("Song position")
            .accessibilityValue("\(elapsed) of \(total)")
            .accessibilityIdentifier("song-position")
            HStack {
                Text(elapsed).accessibilityIdentifier("elapsed-time")
                Spacer()
                Text(total)
            }
            .amphionType(.notation)
            .foregroundStyle(ColorToken.muted.color)
        }
        .accessibilityElement(children: .contain)
    }
}
