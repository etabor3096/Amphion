#if DEBUG
import AVFoundation
import Foundation

/// A stand-in for the microphone that UI tests switch on with the launch argument `-uitest-fake-recorder`, because a
/// simulator without microphone input, such as a hosted CI runner, can't record. It "records" a quiet tone for as long as
/// the recording runs. The permission prompt, the local audio store and the screens are the real ones. Debug builds only.
@MainActor
final class ScriptedAudioRecorder: AudioRecording {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-uitest-fake-recorder") }

    let fileExtension = "wav"
    private var started: Date?
    private var url: URL?
    private var limit: TimeInterval = 0
    private var ended: (@MainActor (RecordingEnd) -> Void)?
    private var timeout: Task<Void, Never>?

    var elapsed: TimeInterval { started.map { min(Date().timeIntervalSince($0), limit) } ?? 0 }
    var level: Double { started == nil ? 0 : 0.2 + 0.6 * abs(sin(elapsed * 4)) }

    func start(to url: URL, limit: TimeInterval, ended: @escaping @MainActor (RecordingEnd) -> Void) throws {
        self.url = url
        self.limit = limit
        self.ended = ended
        started = Date()
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(limit))
            self?.finish()
        }
    }

    func stop() {
        finish()
    }

    private func finish() {
        guard let url, let ended else { return }
        let seconds = elapsed
        timeout?.cancel()
        self.ended = nil
        started = nil
        try? Self.writeTone(to: url, seconds: max(seconds, 0.5))
        ended(.finished)
    }

    /// A 220 Hz tone as a mono 16-bit WAV at 8 kHz, which keeps a 4:05 file small.
    private static func writeTone(to url: URL, seconds: TimeInterval) throws {
        let rate = 8_000.0
        let file = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            ])
        var remaining = Int(seconds * rate)
        var frame = 0
        while remaining > 0 {
            let count = min(remaining, 8_000)
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(count))!
            buffer.frameLength = AVAudioFrameCount(count)
            for index in 0..<count {
                buffer.floatChannelData![0][index] = 0.1 * Float(sin(2 * .pi * 220 * Double(frame + index) / rate))
            }
            try file.write(from: buffer)
            frame += count
            remaining -= count
        }
    }
}
#endif
