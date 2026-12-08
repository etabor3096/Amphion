import AVFoundation
import XCTest

@testable import Amphion

/// The engine is rendered offline, so these check the real player and its render time without audio hardware.
///
/// The test file is a ramp: every sample's value says where in the file it is, so what comes out of the engine shows
/// which moment of the audio is being played.
@MainActor
final class PlaybackEngineTests: XCTestCase {
    private let sampleRate = 44100.0
    private let length = 10.0
    private let chunk: AVAudioFrameCount = 1024
    private var url: URL!

    override func setUp() async throws {
        url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
        try write(to: url) { frame, frames in Float(frame) / Float(frames) * 0.9 }
    }

    /// Two channels, so the mixer leaves the level as it is.
    private func write(to url: URL, sample: (_ frame: Int, _ frames: Int) -> Float) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let frames = AVAudioFrameCount(length * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            let value = sample(i, Int(frames))
            buffer.floatChannelData![0][i] = value
            buffer.floatChannelData![1][i] = value
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: url)
    }

    private func engine() throws -> PlaybackEngine {
        try PlaybackEngine(url: url, offlineFrames: chunk)
    }

    /// Renders `seconds` of output and returns the song time of the last sample heard.
    @discardableResult
    private func play(_ engine: PlaybackEngine, for seconds: Double) throws -> Double {
        var remaining = AVAudioFrameCount(seconds * sampleRate)
        var last: Float = 0
        while remaining > 0 {
            let buffer = try engine.render(min(chunk, remaining))
            last = buffer.floatChannelData![0][Int(buffer.frameLength) - 1]
            remaining -= buffer.frameLength
        }
        return Double(last) / 0.9 * length
    }

    func testSongTimeFollowsTheAudio() throws {
        let engine = try engine()
        XCTAssertEqual(engine.duration, length, accuracy: 0.001)
        engine.play()

        let heard = try play(engine, for: 2)

        XCTAssertEqual(heard, 2, accuracy: 0.01)
        XCTAssertEqual(engine.currentSongTime(), heard, accuracy: 0.01)
    }

    func testPauseHoldsSongTimeAndResumeCarriesOn() throws {
        let engine = try engine()
        engine.play()
        try play(engine, for: 1.5)
        engine.pause()
        let paused = engine.currentSongTime()

        XCTAssertFalse(engine.isPlaying)
        XCTAssertEqual(engine.currentSongTime(), paused)

        engine.play()
        let heard = try play(engine, for: 1)
        XCTAssertEqual(heard, paused + 1, accuracy: 0.01, "Resume plays on from where it stopped")
        XCTAssertEqual(engine.currentSongTime(), heard, accuracy: 0.01)
    }

    func testSeekWhilePausedThenPlay() throws {
        let engine = try engine()
        engine.seek(to: 6)
        XCTAssertEqual(engine.currentSongTime(), 6)

        engine.play()
        let heard = try play(engine, for: 0.5)

        XCTAssertEqual(heard, 6.5, accuracy: 0.01)
        XCTAssertEqual(engine.currentSongTime(), heard, accuracy: 0.01)
    }

    func testSeekWhilePlayingJumps() throws {
        let engine = try engine()
        engine.play()
        try play(engine, for: 1)
        engine.seek(to: 4)

        XCTAssertTrue(engine.isPlaying)
        let heard = try play(engine, for: 1)
        XCTAssertEqual(heard, 5, accuracy: 0.01)
    }

    func testNoDriftAfterTwentyJumps() throws {
        let engine = try engine()
        engine.play()
        var target = 0.0
        for jump in 0..<20 {
            target = Double((jump * 7) % 8) + 0.25
            engine.seek(to: target)
            try play(engine, for: 0.2)
        }

        let heard = try play(engine, for: 0.5)

        XCTAssertEqual(heard, target + 0.7, accuracy: 0.01)
        XCTAssertEqual(engine.currentSongTime(), heard, accuracy: 0.01)
    }

    func testSeekStaysInsideTheSong() throws {
        let engine = try engine()
        engine.seek(to: -3)
        XCTAssertEqual(engine.currentSongTime(), 0)
        engine.seek(to: 300)
        XCTAssertEqual(engine.currentSongTime(), length, accuracy: 0.001)
    }

    func testHalfSpeedMovesSongTimeHalfAsFast() throws {
        let engine = try engine()
        engine.setRate(0.5)
        engine.play()
        try play(engine, for: 4)

        XCTAssertEqual(engine.currentSongTime(), 2, accuracy: 0.15)
    }

    /// A click one second into the file is heard about two seconds in at half speed, and the clock must say one second
    /// at that moment.
    func testHalfSpeedStaysInStepWithTheAudio() throws {
        let clicks = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: clicks) }
        let rate = Int(sampleRate)
        try write(to: clicks) { frame, _ in frame >= rate && frame < rate + 64 ? 0.9 : 0 }
        let engine = try PlaybackEngine(url: clicks, offlineFrames: 512)
        engine.setRate(0.5)
        engine.play()

        var heardAt: Double?
        for _ in 0..<(4 * rate / 512) {
            let buffer = try engine.render(512)
            if (0..<Int(buffer.frameLength)).contains(where: { abs(buffer.floatChannelData![0][$0]) > 0.15 }) {
                heardAt = engine.currentSongTime()
                break
            }
        }

        XCTAssertEqual(try XCTUnwrap(heardAt, "The click was heard"), 1, accuracy: 0.03)
    }

    func testChangingSpeedWhilePlayingKeepsThePlace() throws {
        let engine = try engine()
        engine.play()
        try play(engine, for: 2)
        engine.setRate(0.75)

        XCTAssertTrue(engine.isPlaying)
        try play(engine, for: 2)
        XCTAssertEqual(engine.currentSongTime(), 3.5, accuracy: 0.05)
        engine.setRate(1)
        let heard = try play(engine, for: 1)
        XCTAssertEqual(heard, 4.5, accuracy: 0.05)
        XCTAssertEqual(engine.currentSongTime(), heard, accuracy: 0.01)
    }

    /// With real audio output, song time moves with the wall clock. Skips where there is no audio output.
    func testSongTimeMovesInRealTime() async throws {
        let engine = try PlaybackEngine(url: url)
        defer { engine.close() }
        engine.play()
        try XCTSkipUnless(engine.isPlaying, "This machine has no audio output")
        try await Task.sleep(for: .seconds(1))
        let first = engine.currentSongTime()
        try XCTSkipUnless(first > 0.1, "This machine has no audio output")
        try await Task.sleep(for: .seconds(1))
        let second = engine.currentSongTime()

        XCTAssertEqual(first, 1, accuracy: 0.35)
        XCTAssertEqual(second - first, 1, accuracy: 0.15)
    }

    /// iOS stops the engine by itself when the audio hardware changes, before it says so.
    func testThePlaceIsKeptWhenTheSystemStopsTheEngine() throws {
        let engine = try engine()
        engine.seek(to: 1)
        engine.play()
        try play(engine, for: 3)
        let before = engine.currentSongTime()

        engine.stopOutput()

        XCTAssertEqual(engine.currentSongTime(), before, accuracy: 0.01)
        engine.pause()
        XCTAssertEqual(engine.currentSongTime(), before, accuracy: 0.01)
        engine.play()
        let heard = try play(engine, for: 1)
        XCTAssertEqual(heard, before + 1, accuracy: 0.01)
    }

    func testSeekingToTheEndWhilePlayingStopsThere() throws {
        let engine = try engine()
        engine.play()
        try play(engine, for: 1)

        engine.seek(to: length)

        XCTAssertFalse(engine.isPlaying)
        XCTAssertEqual(engine.currentSongTime(), length, accuracy: 0.001)
        engine.play()
        XCTAssertEqual(engine.currentSongTime(), 0, accuracy: 0.01, "Play at the end starts the song again")
    }

    func testAClosedEngineStaysQuiet() throws {
        let engine = try engine()
        engine.close()
        engine.play()
        XCTAssertFalse(engine.isPlaying)
    }

    /// US-13: slowing down must not change the pitch. A 440 Hz tone is played at each speed and its cycles are counted.
    func testPitchIsUnchangedAtEverySpeed() throws {
        let tone = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: tone) }
        let sampleRate = sampleRate
        try write(to: tone) { frame, _ in Float(sin(2 * Double.pi * 440 * Double(frame) / sampleRate)) * 0.5 }

        for percent in SongPlayer.speeds {
            let engine = try PlaybackEngine(url: tone, offlineFrames: chunk)
            engine.setRate(Double(percent) / 100)
            engine.play()
            // Skips the start, while the stretched sound builds up.
            try play(engine, for: 0.5)
            var samples: [Float] = []
            while samples.count < Int(sampleRate) {
                let buffer = try engine.render(chunk)
                samples += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
            }
            let cycles = zip(samples, samples.dropFirst()).count { $0 < 0 && $1 >= 0 }
            let heard = Double(cycles) * sampleRate / Double(samples.count)

            XCTAssertEqual(heard, 440, accuracy: 440 * 0.02, "At \(percent)%")
        }
    }

    func testTheTimelineWrapsAtTheEndOfTheLoop() {
        let timeline = PlaybackTimeline(start: 1.5, loop: 2..<3)
        for (played, expected) in [(0.0, 1.5), (1.0, 2.5), (1.5, 2.0), (2.0, 2.5), (2.5, 2.0), (12.75, 2.25)] {
            XCTAssertEqual(timeline.songTime(played: played), expected, accuracy: 1e-9, "after \(played) s")
        }
        XCTAssertEqual(PlaybackTimeline(start: 5, loop: 2..<3).songTime(played: 1), 6, "Past the loop, it plays on")
        XCTAssertEqual(PlaybackTimeline(start: 5, loop: nil).songTime(played: -0.2), 5)
    }

    func testALoopRepeatsWithNoGapAndTheClockFollows() throws {
        let engine = try engine()
        engine.setLoop(2..<3)
        engine.seek(to: 1.5)
        engine.play()

        // 1.5 s to reach the end of the loop, then two whole turns and a quarter.
        let heard = try play(engine, for: 1.5 + 2.25)

        XCTAssertEqual(heard, 2.25, accuracy: 0.01)
        XCTAssertEqual(engine.currentSongTime(), heard, accuracy: 0.01)
    }

    func testALoopOutsideTheAudioIsIgnored() throws {
        let engine = try engine()
        engine.setLoop((length + 1)..<(length + 2))
        XCTAssertNil(engine.loop)
        engine.setLoop(9..<(length + 2))
        XCTAssertEqual(try XCTUnwrap(engine.loop).upperBound, length, accuracy: 0.001)
    }

    func testClearingTheLoopPlaysOn() throws {
        let engine = try engine()
        engine.setLoop(1..<2)
        engine.seek(to: 1)
        engine.play()
        try play(engine, for: 1.5)
        engine.setLoop(nil)

        let heard = try play(engine, for: 1)

        XCTAssertEqual(heard, 2.5, accuracy: 0.01)
    }

    func testTheLoopWorksSlowedDown() throws {
        let engine = try engine()
        engine.setRate(0.5)
        engine.setLoop(2..<3)
        engine.seek(to: 2)
        engine.play()

        // Five seconds at half speed is 2.5 s of the song: two turns and a half.
        try play(engine, for: 5)

        XCTAssertEqual(engine.currentSongTime(), 2.5, accuracy: 0.05)
    }

    /// Wireless headphones play late, so the clock says what is being heard, not what has left the player.
    func testTheDelayHoldsTheClockBack() throws {
        let engine = try engine()
        engine.extraDelay = 0.2
        engine.seek(to: 1)
        engine.play()
        XCTAssertEqual(engine.currentSongTime(), 1, accuracy: 0.001, "Never earlier than where it started")

        let sent = try play(engine, for: 2)

        XCTAssertEqual(engine.currentSongTime(), sent - 0.2, accuracy: 0.01)
        engine.extraDelay = -0.1
        XCTAssertEqual(engine.currentSongTime(), sent + 0.1, accuracy: 0.01)
    }

    func testAnEarlierHighlightNeverSkipsAudioOnPause() throws {
        let engine = try engine()
        engine.extraDelay = -0.3
        engine.play()
        let sent = try play(engine, for: 2)

        engine.pause()

        XCTAssertEqual(engine.currentSongTime(), sent, accuracy: 0.01)
        engine.play()
        XCTAssertEqual(try play(engine, for: 1), sent + 1, accuracy: 0.01)
    }

    func testTheSavedDelayIsKeptInRange() throws {
        let suite = "sound-delay-tests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(SoundDelay.seconds(in: defaults), 0)
        defaults.set(120.0, forKey: SoundDelay.storageKey)
        XCTAssertEqual(SoundDelay.seconds(in: defaults), 0.12, accuracy: 1e-9)
        defaults.set(900.0, forKey: SoundDelay.storageKey)
        XCTAssertEqual(SoundDelay.seconds(in: defaults), 0.3, accuracy: 1e-9)
        XCTAssertEqual([0, 120, -40].map { SoundDelay.label($0) }, ["0 ms", "+120 ms", "-40 ms"])
    }

    func testSpeedStaysBetweenHalfAndFull() throws {
        let engine = try engine()
        engine.setRate(0.1)
        XCTAssertEqual(engine.rate, 0.5)
        engine.setRate(2)
        XCTAssertEqual(engine.rate, 1)
    }
}
