import AVFoundation
import Observation
import QuartzCore
import os

/// How the player's own count of what it has played maps onto song time, with or without a loop.
struct PlaybackTimeline: Equatable, Sendable {
    /// The song time of the first thing scheduled.
    var start: TimeInterval = 0
    /// Playback that starts before the end of the loop goes back to its start each time it gets there.
    var loop: Range<TimeInterval>?

    func songTime(played: TimeInterval) -> TimeInterval {
        let played = max(played, 0)
        guard let loop, start < loop.upperBound else { return start + played }
        let first = loop.upperBound - start
        if played < first { return start + played }
        return loop.lowerBound + (played - first).truncatingRemainder(dividingBy: loop.upperBound - loop.lowerBound)
    }
}

/// Plays a song's local file and is the app's one source of song time (RC-18, DD-14, rule A1).
///
/// Song time comes from the player's own render time: how many of the file's frames it has handed to the output, and the
/// moment the output says they are heard. Nothing here counts time on its own. Views read `currentSongTime()` once per
/// screen refresh. Speed changes keep the pitch (US-13) and change only how fast song time moves.
@MainActor
@Observable
final class PlaybackEngine {
    /// The slowest and fastest the user can choose.
    static let rates: ClosedRange<Double> = 0.5...1.0
    /// How far ahead of what is heard the player runs while the speed unit is in the chain: the unit takes in audio
    /// before it can stretch it. Measured by rendering clicks offline: 74 to 90 ms of the file at 22.05 to 96 kHz, and
    /// the same at 50% and 75%. `testHalfSpeedStaysInStepWithTheAudio` checks it.
    private static let stretchLead = 0.08
    /// The most the clock reaches past the player's last render time. Renders come much closer together than this, so
    /// reaching further would mean the audio has stalled, and song time must not move on without it.
    private static let longestReach = 0.1

    private static let log = Logger(subsystem: "com.etabor3096.amphion", category: "playback")

    let duration: TimeInterval
    private(set) var isPlaying = false
    /// 1 is the song's own speed.
    private(set) var rate = 1.0

    /// The part being repeated (US-14), or `nil`.
    private(set) var loop: Range<TimeInterval>?

    /// The user's correction on top of the delay iOS reports for the headphones or speaker, in seconds of real time.
    var extraDelay: TimeInterval = 0

    private let file: AVAudioFile
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let usesAudioSession: Bool
    /// Where playback is when it is not playing.
    private var position: TimeInterval = 0
    /// What is scheduled on the player.
    private var timeline = PlaybackTimeline()
    /// The last time read from the player. iOS stops the engine by itself when the audio hardware changes, and a
    /// stopped player has no render time, so this is where the song was.
    @ObservationIgnored private var lastHeard: TimeInterval = 0
    private var usedAudioSession = false
    private var isClosed = false
    /// Changes with every schedule, so the end of an old one is ignored.
    private var generation = 0
    private var observers: [NSObjectProtocol] = []

    private var sampleRate: Double { file.processingFormat.sampleRate }

    /// `offlineFrames` renders without audio hardware, for tests: nothing is heard until the test calls `render`.
    init(url: URL, offlineFrames: AVAudioFrameCount? = nil) throws {
        file = try AVAudioFile(forReading: url)
        duration = Double(file.length) / file.processingFormat.sampleRate
        usesAudioSession = offlineFrames == nil

        engine.attach(player)
        engine.attach(timePitch)
        if let offlineFrames {
            try engine.enableManualRenderingMode(
                .offline, format: file.processingFormat, maximumFrameCount: offlineFrames)
        }
        connect(stretched: false)
        if usesAudioSession { observeInterruptions() }
    }

    /// Seconds into the audio file that are being heard now. This is the only clock synced views may use.
    func currentSongTime() -> TimeInterval {
        guard isPlaying else { return position }
        guard let rendered = player.lastRenderTime, rendered.isSampleTimeValid,
            let played = player.playerTime(forNodeTime: rendered)
        else { return lastHeard }

        var seconds = Double(played.sampleTime) / played.sampleRate
        if rendered.isHostTimeValid {
            // The render time says when its first frame reaches the output, which is usually a moment from now and, a
            // screen refresh later, a moment ago.
            let since = CACurrentMediaTime() - AVAudioTime.seconds(forHostTime: rendered.hostTime)
            seconds += min(since, Self.longestReach) * rate
        }
        if rate != 1 { seconds -= Self.stretchLead }
        // The sound reaches the ear this much later than it leaves the player, mostly on wireless headphones.
        let outputDelay = usesAudioSession ? AVAudioSession.sharedInstance().outputLatency : 0
        let delay = outputDelay + extraDelay
        // Where to carry on from after a pause: never past what the player has sent, or audio would be skipped when the
        // user's adjustment moves the highlight earlier.
        lastHeard = min(timeline.songTime(played: seconds - max(delay, 0) * rate), duration)
        return min(timeline.songTime(played: seconds - delay * rate), duration)
    }

    func play() {
        guard !isPlaying, !isClosed else { return }
        // Play at the end starts the song, or the loop, again.
        if position >= duration - 0.05 { position = loop?.lowerBound ?? 0 }
        resume()
    }

    /// Carries on from `position`, as after a seek or a speed change. At the very end there is nothing left to play.
    private func resume() {
        guard position < duration - 0.05 else {
            position = duration
            engine.pause()
            return
        }
        do {
            try start()
        } catch {
            Self.log.error("The song would not play: \(String(describing: error), privacy: .public)")
        }
    }

    func pause() {
        guard isPlaying else { return }
        // Reading the clock brings `lastHeard` up to now.
        _ = currentSongTime()
        position = lastHeard
        halt()
        engine.pause()
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func seek(to time: TimeInterval) {
        let wasPlaying = isPlaying
        if wasPlaying { halt() }
        position = min(max(time, 0), duration)
        if wasPlaying { resume() }
    }

    func setRate(_ new: Double) {
        let new = min(max(new, Self.rates.lowerBound), Self.rates.upperBound)
        guard new != rate else { return }
        // Restarting from the heard position keeps the clock exact across the change.
        let wasPlaying = isPlaying
        if wasPlaying { pause() }
        let stretched = rate != 1
        rate = new
        timePitch.rate = Float(new)
        if stretched != (new != 1) {
            engine.stop()
            connect(stretched: new != 1)
        }
        if wasPlaying { resume() }
    }

    /// Repeats a part of the song until cleared with `nil`. The audio goes back to the start of the part with no gap.
    func setLoop(_ new: Range<TimeInterval>?) {
        // Kept inside the audio. A part that lies wholly outside it is no loop.
        let new = new.flatMap { part -> Range<TimeInterval>? in
            let start = min(max(part.lowerBound, 0), duration)
            let end = min(max(part.upperBound, 0), duration)
            return start < end ? start..<end : nil
        }
        guard new != loop else { return }
        let wasPlaying = isPlaying
        if wasPlaying { pause() }
        loop = new
        if wasPlaying { resume() }
    }

    /// Stops and lets go of the audio hardware, when the Song screen closes.
    func close() {
        pause()
        isClosed = true
        engine.stop()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        // Only if this engine turned it on, so closing a song that never played leaves other audio alone.
        if usedAudioSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// Stops the engine as iOS does when the audio hardware changes, for a test.
    func stopOutput() {
        engine.stop()
    }

    /// Renders the next frames in a test and returns them.
    func render(_ frames: AVAudioFrameCount) throws -> AVAudioPCMBuffer {
        let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: frames)!
        _ = try engine.renderOffline(frames, to: buffer)
        return buffer
    }

    /// At full speed the player goes straight to the output, so the sound is untouched and the clock is exact.
    private func connect(stretched: Bool) {
        engine.disconnectNodeOutput(player)
        engine.disconnectNodeOutput(timePitch)
        if stretched {
            engine.connect(player, to: timePitch, format: file.processingFormat)
            engine.connect(timePitch, to: engine.mainMixerNode, format: file.processingFormat)
        } else {
            engine.connect(player, to: engine.mainMixerNode, format: file.processingFormat)
        }
    }

    private func start() throws {
        let frame = AVAudioFramePosition((position * sampleRate).rounded())
        guard file.length - frame > 0 else { return }
        if usesAudioSession {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            usedAudioSession = true
        }
        if !engine.isRunning { try engine.start() }

        generation += 1
        timeline = PlaybackTimeline(start: Double(frame) / sampleRate, loop: nil)
        if let loop, case let end = self.frame(at: loop.upperBound), frame < end {
            try schedule(loop, from: frame, to: end)
        } else {
            schedule(from: frame)
        }
        lastHeard = timeline.start
        player.play()
        isPlaying = true
    }

    private func frame(at time: TimeInterval) -> AVAudioFramePosition {
        min(AVAudioFramePosition((time * sampleRate).rounded()), file.length)
    }

    /// The rest of the song, once.
    private func schedule(from frame: AVAudioFramePosition) {
        let current = generation
        player.scheduleSegment(
            file, startingFrame: frame, frameCount: AVAudioFrameCount(file.length - frame), at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor in self?.reachedEnd(of: current) }
        }
    }

    /// From `frame` to the end of the loop, then the loop over and over. Both are queued up front, so the player runs
    /// from one into the next without a gap.
    private func schedule(
        _ loop: Range<TimeInterval>, from frame: AVAudioFramePosition, to end: AVAudioFramePosition
    ) throws {
        let first = self.frame(at: loop.lowerBound)
        let length = AVAudioFrameCount(max(end - first, 1))
        // Read through a file of its own, so it doesn't move the position of the one being played.
        let source = try AVAudioFile(forReading: file.url)
        source.framePosition = first
        guard let repeated = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: length) else {
            return schedule(from: frame)
        }
        try source.read(into: repeated, frameCount: length)

        timeline.loop = Double(first) / sampleRate..<Double(end) / sampleRate
        player.scheduleSegment(
            file, startingFrame: frame, frameCount: AVAudioFrameCount(end - frame), at: nil, completionHandler: nil)
        player.scheduleBuffer(repeated, at: nil, options: .loops, completionHandler: nil)
    }

    private func halt() {
        generation += 1
        // Stopping also resets the player's own timeline, so the next schedule counts from zero.
        player.stop()
        // Drops the audio it had taken in, so it is not heard again after a seek.
        timePitch.reset()
        isPlaying = false
    }

    private func reachedEnd(of finished: Int) {
        guard finished == generation, isPlaying else { return }
        halt()
        position = duration
        engine.pause()
    }

    /// A phone call, or headphones coming out, pauses the song so the tab doesn't run on without sound.
    private func observeInterruptions() {
        let center = NotificationCenter.default
        let pause: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }
        }
        observers = [
            center.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: .main, using: pause),
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main, using: pause),
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) {
                [weak self] note in
                let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
                MainActor.assumeIsolated { self?.pause() }
            },
        ]
    }
}
