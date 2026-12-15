import AVFoundation
import os

/// How a recording ended.
enum RecordingEnd: Equatable, Sendable {
    /// Stopped by `stop()`, or the time limit passed. The file holds everything recorded.
    case finished
    /// A call, an alarm or another app took the microphone. The file holds what was recorded until then.
    case interrupted
    /// The recorder failed. The file can't be trusted.
    case failed
}

enum AudioRecorderError: Error, Equatable {
    /// The microphone is not available, for example because a call is using it.
    case couldNotStart
}

/// Records from the microphone into a file. A protocol, so tests can run without a microphone.
@MainActor
protocol AudioRecording: AnyObject {
    /// The extension of the file it records, which tells the decoder the format.
    var fileExtension: String { get }
    /// Seconds recorded so far, or 0 when not recording.
    var elapsed: TimeInterval { get }
    /// How loud the sound is now, from 0 (quiet) to 1 (loud).
    var level: Double { get }
    /// Starts recording into `url`. It stops by itself after `limit` seconds. `ended` is called once, whenever the
    /// recording ends, including after `stop()`. It is never called if this throws.
    func start(to url: URL, limit: TimeInterval, ended: @escaping @MainActor (RecordingEnd) -> Void) throws
    /// Ends the recording now. Does nothing if it already ended.
    func stop()
}

/// Records with `AVAudioRecorder`, as mono AAC in an M4A file: a format Amphion also accepts as an upload (RC-07).
///
/// It records only between `start` and the end of the recording, and it deactivates the audio session afterward, so
/// the app never listens in the background (RC-05). The app has no background audio mode.
@MainActor
final class SystemAudioRecorder: NSObject, AudioRecording, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?
    private var ended: (@MainActor (RecordingEnd) -> Void)?
    private var interruption: (any NSObjectProtocol)?

    let fileExtension = "m4a"

    var elapsed: TimeInterval { recorder?.currentTime ?? 0 }

    var level: Double {
        guard let recorder else { return 0 }
        recorder.updateMeters()
        // Meter readings run from -160 dB (silence) to 0 dB. Anything quieter than -50 dB looks like silence.
        let decibels = Double(recorder.averagePower(forChannel: 0))
        return min(1, max(0, (decibels + 50) / 50))
    }

    func start(to url: URL, limit: TimeInterval, ended: @escaping @MainActor (RecordingEnd) -> Void) throws {
        finish(.finished)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
            let recorder = try AVAudioRecorder(
                url: url,
                settings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 44_100.0,
                    AVNumberOfChannelsKey: 1,
                    // No bit rate: 128 kbps is not valid for mono at 44.1 kHz and the recorder refuses to start.
                    AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
                ])
            recorder.delegate = self
            recorder.isMeteringEnabled = true
            guard recorder.record(forDuration: limit) else { throw AudioRecorderError.couldNotStart }
            self.recorder = recorder
        } catch {
            Logger(subsystem: "com.etabor3096.amphion", category: "recording")
                .error("Could not start recording: \(String(describing: error), privacy: .public)")
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw AudioRecorderError.couldNotStart
        }
        self.ended = ended
        interruption = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { self?.finish(.interrupted) }
        }
    }

    func stop() {
        finish(.finished)
    }

    /// The one place a recording ends, so `ended` is called once however it ends.
    private func finish(_ end: RecordingEnd) {
        guard let recorder, let ended else { return }
        recorder.stop()
        self.recorder = nil
        self.ended = nil
        if let interruption {
            NotificationCenter.default.removeObserver(interruption)
            self.interruption = nil
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        ended(end)
    }

    // The system calls these on the main thread, but they are not marked as running there. A call that arrives after
    // `stop()` belongs to a recorder that is already gone, and must not end a newer recording.
    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let caller = ObjectIdentifier(recorder)
        Task { @MainActor in
            if self.isCurrent(caller) { self.finish(flag ? .finished : .failed) }
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: (any Error)?) {
        let caller = ObjectIdentifier(recorder)
        Task { @MainActor in
            if self.isCurrent(caller) { self.finish(.failed) }
        }
    }

    private func isCurrent(_ caller: ObjectIdentifier) -> Bool {
        recorder.map(ObjectIdentifier.init) == caller
    }
}
