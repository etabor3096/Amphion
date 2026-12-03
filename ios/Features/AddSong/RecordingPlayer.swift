import AVFoundation
import Observation
import os

/// Plays the recording back so the user can check it before keeping it. This is only a replay of the saved file: the
/// song-time clock and synced playback are separate work (P5-04).
@MainActor
@Observable
final class RecordingPlayer: NSObject, AVAudioPlayerDelegate {
    private static let log = Logger(subsystem: "com.etabor3096.amphion", category: "replay")
    private(set) var isPlaying = false
    private var player: AVAudioPlayer?

    func toggle(_ audio: StoredAudio) {
        isPlaying ? stop() : play(audio)
    }

    func stop() {
        // Nothing was playing, so the audio session isn't this player's to deactivate. It may be in use for recording.
        guard let player else { return }
        player.stop()
        self.player = nil
        isPlaying = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func play(_ audio: StoredAudio) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            let player = try AVAudioPlayer(contentsOf: audio.url)
            player.delegate = self
            guard player.play() else {
                Self.log.error("The recording would not play")
                return release()
            }
            self.player = player
            isPlaying = true
        } catch {
            Self.log.error("The recording would not play: \(String(describing: error), privacy: .public)")
            release()
        }
    }

    /// Playback never started, so there is no player to stop, but the session was made active for it.
    private func release() {
        isPlaying = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // The system calls this on the main thread, but it is not marked as running there.
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.stop() }
    }
}
