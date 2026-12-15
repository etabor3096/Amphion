import SwiftUI

/// Recording with the microphone (US-04): the permission explainer, then Record, Stop and Replay. The demo's screens
/// `08-record` and `05-add-song` are the reference. Choosing a folder and naming the song belong to the review step (P3-04).
struct RecordScreen: View {
    let model: RecordingModel
    /// The user chose to keep the recording.
    let onKeep: (StoredAudio) -> Void
    /// The user left without keeping anything. Whatever was recorded is already removed.
    let onClose: () -> Void

    @State private var player = RecordingPlayer()
    @State private var confirmsDiscard = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .largeTitle) private var timerSize: CGFloat = 48

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                switch model.step {
                case .explainer: explainer
                case .microphoneOff: microphoneOff
                case .ready, .recording: recorder
                case .saving: saving
                case .recorded(let audio): recorded(audio)
                case .failed: failed
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 56)
            .padding(.bottom, 24)
        }
        .overlay(alignment: .topLeading) { cancelButton }
        .foregroundStyle(ColorToken.text.color)
        .background(ColorToken.background.color.ignoresSafeArea())
        .confirmationDialog("Discard this recording?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { discardAndClose() }
            Button("Keep recording", role: .cancel) {}
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                player.stop()
                model.leave()
            case .active:
                model.refreshAccess()
            default:
                break
            }
        }
        .onChange(of: model.step) { _, step in
            announce(step)
        }
        .onChange(of: model.step.isRecorded) { _, isRecorded in
            if !isRecorded { player.stop() }
        }
        .onDisappear {
            player.stop()
            model.leave()
        }
    }

    // MARK: Steps

    private var explainer: some View {
        Group {
            iconTile("mic.fill")
            heading(eyebrow: String(localized: "Microphone"), title: String(localized: "Record only when you choose"))
            Text("Amphion uses your microphone only while you're recording a song. It never listens in the background.")
                .amphionType(.bodyLarge)
                .foregroundStyle(ColorToken.muted.color)
                .multilineTextAlignment(.center)
            Button("Allow Microphone") {
                Task { await model.allowMicrophone() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("allow-microphone")
            Button("Not now", action: onClose)
                .buttonStyle(QuietButtonStyle())
                .accessibilityIdentifier("not-now")
        }
    }

    private var microphoneOff: some View {
        Group {
            iconTile("mic.slash.fill")
            heading(eyebrow: String(localized: "Record"), title: String(localized: "Microphone is off"))
            Text("Turn on microphone access in iPhone Settings when you're ready to record.")
                .amphionType(.bodyLarge)
                .foregroundStyle(ColorToken.muted.color)
                .multilineTextAlignment(.center)
            Button("Open iPhone Settings") {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("open-settings")
            Button("Back", action: onClose)
                .buttonStyle(QuietButtonStyle())
                .accessibilityIdentifier("back")
        }
    }

    private var recorder: some View {
        Group {
            heading(
                eyebrow: String(localized: "Record"),
                title: model.isRecording ? String(localized: "Listening…") : String(localized: "Ready to record"))
            Label("The mic only listens while you're recording.", systemImage: "lock")
                .amphionType(.body)
                .foregroundStyle(ColorToken.muted.color)
                .multilineTextAlignment(.center)
            Waveform(levels: model.levels, isLive: model.isRecording)
                .padding(.vertical, 12)
            timer(model.elapsed)
            Button {
                if model.isRecording { model.stopRecording() } else { model.startRecording() }
            } label: {
                Image(systemName: model.isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(ReadableColor.primaryFill.color, in: Circle())
                    .overlay(Circle().strokeBorder(ColorToken.primary.color.opacity(0.25), lineWidth: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.isRecording ? "Stop recording" : "Start recording")
            .accessibilityIdentifier("record-button")
            Text(model.isRecording ? "Tap to stop" : "Tap to record")
                .amphionType(.label)
                .foregroundStyle(ColorToken.muted.color)
                .accessibilityHidden(true)
        }
    }

    private var saving: some View {
        Group {
            heading(eyebrow: String(localized: "Record"), title: String(localized: "Saving…"))
            ProgressView()
                .accessibilityLabel("Saving your recording")
        }
    }

    private func recorded(_ audio: StoredAudio) -> some View {
        Group {
            heading(eyebrow: String(localized: "Record"), title: String(localized: "Recording done"))
            if let notice = model.notice {
                Notice(text: notice)
            }
            ReplayCard(audio: audio, player: player)
            Button("Use this recording") {
                player.stop()
                onKeep(audio)
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("use-recording")
            Button("Record again") {
                Task { await model.recordAgain() }
            }
            .buttonStyle(QuietButtonStyle())
            .accessibilityIdentifier("record-again")
        }
    }

    private var failed: some View {
        Group {
            iconTile("exclamationmark.triangle.fill")
            heading(eyebrow: String(localized: "Record"), title: String(localized: "Couldn't record"))
            if let notice = model.notice {
                Text(notice)
                    .amphionType(.bodyLarge)
                    .foregroundStyle(ColorToken.muted.color)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("record-failed-message")
            }
            Button("Try again") {
                Task { await model.recordAgain() }
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("try-again")
            Button("Back", action: onClose)
                .buttonStyle(QuietButtonStyle())
                .accessibilityIdentifier("back")
        }
    }

    // MARK: Pieces

    private func timer(_ seconds: TimeInterval) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(SongLength.text(seconds))
                .font(.system(size: timerSize, weight: .semibold, design: .monospaced))
            Text("/ \(SongLength.text(SongLength.limit))")
                .amphionType(.bodyLarge)
                .foregroundStyle(ColorToken.muted.color)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Recording time")
        .accessibilityValue("\(SongLength.text(seconds)) of \(SongLength.text(SongLength.limit))")
        .accessibilityIdentifier("record-timer")
    }

    private func iconTile(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 36))
            .foregroundStyle(.white)
            .frame(width: 84, height: 84)
            .background(ReadableColor.primaryFill.color, in: RoundedRectangle(cornerRadius: 24))
            .padding(.top, 40)
            .accessibilityHidden(true)
    }

    private func heading(eyebrow: String, title: String) -> some View {
        VStack(spacing: 8) {
            Text(eyebrow.uppercased())
                .amphionType(.label)
                .tracking(2)
                .foregroundStyle(ReadableColor.primary.color)
            Text(title)
                .amphionType(.heading)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("record-heading")
        }
    }

    /// Leaving needs a yes once there is a recording to lose.
    private var cancelButton: some View {
        Group {
            switch model.step {
            case .recording, .recorded:
                Button("Cancel") { confirmsDiscard = true }
                    .accessibilityIdentifier("cancel-recording")
            case .ready:
                Button("Cancel", action: onClose)
                    .accessibilityIdentifier("cancel-recording")
            default:
                EmptyView()
            }
        }
        .amphionType(.bodyLarge)
        .foregroundStyle(ColorToken.muted.color)
        .frame(minHeight: 44)
        .padding(.horizontal, 24)
    }

    private func discardAndClose() {
        player.stop()
        Task {
            await model.discard()
            onClose()
        }
    }

    private func announce(_ step: RecordingModel.Step) {
        let message: String? =
            switch step {
            case .recording: String(localized: "Recording started")
            case .recorded(let audio):
                String(
                    localized: "\(model.notice ?? String(localized: "Recording stopped.")) \(SongLength.text(audio.duration)).")
            case .microphoneOff: String(localized: "Microphone is off")
            case .failed: model.notice
            default: nil
            }
        if let message {
            AccessibilityNotification.Announcement(message).post()
        }
    }
}

extension RecordingModel.Step {
    var isRecorded: Bool {
        if case .recorded = self { true } else { false }
    }
}

/// The live loudness bars. They show the recent sound, newest on the right.
private struct Waveform: View {
    let levels: [Double]
    let isLive: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule()
                    .fill((isLive ? ColorToken.primary : ColorToken.border).color)
                    .frame(width: 5, height: 8 + 52 * levels[index])
            }
        }
        .frame(height: 60)
        .accessibilityHidden(true)
    }
}

/// A note about how the recording ended. The icon shows it is a notice without relying on color.
private struct Notice: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "info.circle")
                .accessibilityHidden(true)
            Text(text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("record-notice")
        }
        .amphionType(.label)
        .foregroundStyle(ReadableColor.warning.color)
        .padding(14)
        .background(ColorToken.warning.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.warning.color.opacity(0.28)))
    }
}
