import SwiftUI

/// The controls pinned under the tab: play or pause, and where the song is.
struct PracticeBar: View {
    let player: SongPlayer
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // At the accessibility text sizes the bar takes two lines, the position above the buttons, so the
                // tab keeps most of the screen and nothing is squeezed. The no-audio message moves above the tab
                // (`SongScreen`).
                VStack(spacing: 8) {
                    if player.audio != .unavailable { PlaybackPosition(player: player) }
                    HStack(spacing: 10) {
                        playButton
                        Spacer(minLength: 0)
                        if player.audio != .unavailable {
                            speedMenu
                            loopButton
                        }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    playButton
                    if player.audio == .unavailable {
                        PracticeBar.noAudio
                    } else {
                        PlaybackPosition(player: player)
                            .frame(maxWidth: .infinity)
                        speedMenu
                        loopButton
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(ColorToken.surface.color.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { ColorToken.border.color.frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("practice-bar")
    }

    private var playButton: some View {
        Button {
            player.togglePlayback()
        } label: {
            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 22))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(ReadableColor.primaryFill.color, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(player.audio != .ready)
        .opacity(player.audio == .ready ? 1 : 0.5)
        .accessibilityLabel(player.isPlaying ? "Pause song" : "Play song")
        .accessibilityIdentifier("play-song")
    }

    /// The tab still shows, but this phone does not have the audio it was made from (RC-19), so nothing plays.
    static var noAudio: some View {
        HStack(spacing: 10) {
            Image(systemName: "iphone")
                .font(.system(size: 22))
                .accessibilityHidden(true)
            Text("Synced playback is only available on the iPhone that recorded or uploaded this song.")
                .amphionType(.body)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("no-audio-message")
        }
        .foregroundStyle(ColorToken.muted.color)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var loopButton: some View {
        Button {
            player.toggleLoop()
        } label: {
            ToolLabel(
                text: player.loopStart == nil ? String(localized: "A-B") : String(localized: "Set B"),
                isOn: player.loop != nil)
        }
        .buttonStyle(.plain)
        .disabled(player.audio != .ready)
        .accessibilityLabel(
            player.loop != nil
                ? "Clear loop"
                : player.loopStart == nil
                    ? "Set loop start (A) at the current bar" : "Set loop end (B) at the current bar"
        )
        .accessibilityIdentifier("ab-loop")
    }

    private var speedMenu: some View {
        Menu {
            Picker("Speed", selection: Binding(get: { player.speed }, set: { player.setSpeed($0) })) {
                ForEach(SongPlayer.speeds, id: \.self) { percent in
                    Text("\(percent)%").tag(percent)
                }
            }
        } label: {
            ToolLabel(text: "\(player.speed)%", isOn: player.speed != 100)
        }
        .disabled(player.audio != .ready)
        .accessibilityLabel("Speed")
        .accessibilityValue("\(player.speed)%")
        .accessibilityIdentifier("speed-menu")
    }
}

/// A small square button in the practice bar.
struct ToolLabel: View {
    let text: String
    let isOn: Bool

    var body: some View {
        Text(text)
            .amphionType(.notation)
            .foregroundStyle(isOn ? Color.white : ReadableColor.primary.color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(minWidth: 50, minHeight: 48)
            .background(
                isOn ? ReadableColor.primaryFill.color : ColorToken.primary.color.opacity(0.1),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.primary.color.opacity(0.35)))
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
