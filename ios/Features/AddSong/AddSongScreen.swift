import SwiftUI

/// Recording with the microphone (US-04) or importing an audio file (US-05).
struct AddSongScreen: View {
    @State private var model = AddSongModel()
    @State private var isPicking = false
    /// The Record screen's state while it is open.
    @State private var recording: RecordingModel?

    var body: some View {
        if let recording {
            RecordScreen(
                model: recording,
                onKeep: { audio in
                    self.recording = nil
                    Task { await model.keepRecording(audio) }
                },
                onClose: { self.recording = nil }
            )
        } else {
            choose
        }
    }

    private var choose: some View {
        TabScreen(tab: .addSong) {
            VStack(spacing: 16) {
                recordButton
                uploadButton
                if let message = model.message {
                    ImportMessage(text: message, isError: model.outcome != .added)
                }
                Text("Supported: MP3, M4A, WAV · up to 4:05.")
                    .amphionType(.caption)
                    .foregroundStyle(ColorToken.muted.color)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("supported-files")
            }
            .frame(maxWidth: .infinity)
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: AudioFileType.allCases.map(\.contentType)) {
            result in
            switch result {
            case .success(let url):
                Task { await model.importFile(at: url) }
            case .failure:
                model.pickingFailed()
            }
        }
        .onChange(of: model.message) { _, message in
            if let message {
                AccessibilityNotification.Announcement(message).post()
            }
        }
    }

    private var recordButton: some View {
        Button {
            model.clearMessage()
            recording = RecordingModel()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "mic.fill")
                    .accessibilityHidden(true)
                Text("Record with Mic")
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(model.isChecking)
        .accessibilityIdentifier("record-with-mic")
    }

    private var uploadButton: some View {
        Button {
            model.clearMessage()
            isPicking = true
        } label: {
            HStack(spacing: 10) {
                if model.isChecking {
                    ProgressView()
                } else {
                    Image(systemName: "square.and.arrow.up")
                        .accessibilityHidden(true)
                }
                Text("Upload Audio File")
            }
            .amphionType(.label)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(ColorToken.surfaceRaised.color, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
        }
        .buttonStyle(.plain)
        .disabled(model.isChecking)
        .accessibilityIdentifier("upload-audio-file")
    }
}

/// The result for the last file picked. The icon shows which kind it is without relying on color.
private struct ImportMessage: View {
    let text: String
    let isError: Bool

    private var tint: Color {
        (isError ? ColorToken.error : ColorToken.success).color
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: isError ? "exclamationmark.circle" : "checkmark.circle")
                .accessibilityHidden(true)
            Text(text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("import-message")
        }
        .amphionType(.label)
        .foregroundStyle(tint)
        .padding(14)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tint.opacity(0.28)))
    }
}
