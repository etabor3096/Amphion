import Foundation
import Observation

/// Recording a song with the microphone (US-04, RC-05). Recording starts only when the user taps Record, ends on Stop or
/// at the song length limit, and ends when the user leaves the screen or the app.
@MainActor
@Observable
final class RecordingModel {
    enum Step: Equatable {
        /// The microphone hasn't been asked for yet. The screen says why Amphion needs it first.
        case explainer
        /// The user said no. Only iPhone Settings can turn it on.
        case microphoneOff
        case ready
        case recording
        /// The recording ended and is being copied into the local audio store.
        case saving
        /// Saved on this phone, ready to replay or keep.
        case recorded(StoredAudio)
        /// Nothing was saved.
        case failed
    }

    /// Why a recording that is running is being ended.
    private enum Reason {
        case user, leftScreen, discard
    }

    /// How many recent loudness readings the live display shows.
    static let levelCount = 27

    private(set) var step: Step
    /// Seconds recorded so far. After the recording, its length as saved.
    private(set) var elapsed: TimeInterval = 0
    /// Recent loudness readings, from 0 to 1, oldest first. Empty bars are 0.
    private(set) var levels = [Double](repeating: 0, count: RecordingModel.levelCount)
    /// Something the user should know about how the last recording went, or `nil`.
    private(set) var notice: String?

    private let permission: any MicrophonePermission
    private let recorder: any AudioRecording
    private let makeStore: @Sendable () throws -> LocalAudioStore
    private let folder: URL
    private let songID: String
    private var reason: Reason?
    private var polling: Task<Void, Never>?
    private var saving: Task<Void, Never>?

    /// Each recording gets its own `songID`, which names its folder in the store. `scratch` holds the file while it is
    /// being recorded.
    init(
        permission: any MicrophonePermission = SystemMicrophonePermission(),
        recorder: any AudioRecording = RecordingModel.makeRecorder(),
        makeStore: @escaping @Sendable () throws -> LocalAudioStore = { try LocalAudioStore.app.get() },
        scratch: URL = FileManager.default.temporaryDirectory,
        songID: String = UUID().uuidString
    ) {
        self.permission = permission
        self.recorder = recorder
        self.makeStore = makeStore
        self.folder = scratch
        self.songID = songID
        switch permission.access {
        case .undetermined: step = .explainer
        case .granted: step = .ready
        case .denied: step = .microphoneOff
        }
    }

    /// The microphone recorder. UI tests in Debug builds can swap in a scripted one (`ScriptedAudioRecorder`).
    static func makeRecorder() -> any AudioRecording {
        #if DEBUG
        if ScriptedAudioRecorder.isRequested { return ScriptedAudioRecorder() }
        #endif
        return SystemAudioRecorder()
    }

    var isRecording: Bool { step == .recording }

    /// The saved recording, once there is one.
    var recording: StoredAudio? {
        if case .recorded(let audio) = step { audio } else { nil }
    }

    /// The user tapped Allow Microphone. This shows the system prompt.
    func allowMicrophone() async {
        guard step == .explainer else { return }
        let granted = await permission.request()
        // The user may have left the screen while the prompt was up.
        guard step == .explainer else { return }
        step = granted ? .ready : .microphoneOff
    }

    /// The user may have turned the microphone on in iPhone Settings and come back.
    func refreshAccess() {
        guard step == .microphoneOff, permission.access == .granted else { return }
        step = .ready
    }

    func startRecording() {
        guard step == .ready else { return }
        // The permission can be taken away in Settings while this screen is open.
        guard permission.access == .granted else {
            step = .microphoneOff
            return
        }
        notice = nil
        elapsed = 0
        levels = [Double](repeating: 0, count: Self.levelCount)
        reason = nil
        let url = folder.appending(path: "recording-\(songID).\(recorder.fileExtension)")
        try? FileManager.default.removeItem(at: url)
        do {
            try recorder.start(to: url, limit: SongLength.limit) { [weak self] end in
                self?.recordingEnded(end, file: url)
            }
        } catch {
            notice = String(
                localized: """
                    Amphion couldn't start recording. Make sure no call or other app is using the microphone, then \
                    try again.
                    """)
            step = .failed
            return
        }
        step = .recording
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { return }
                tick()
            }
        }
    }

    /// The user tapped Stop.
    func stopRecording() {
        end(because: .user)
    }

    /// The user left this screen, or the app went to the background. Nothing records out of sight (RC-05).
    func leave() {
        end(because: .leftScreen)
    }

    /// Reads the recorder. The model calls this about ten times a second while recording.
    func tick() {
        guard isRecording else { return }
        elapsed = min(recorder.elapsed, SongLength.limit)
        levels.removeFirst()
        levels.append(recorder.level)
    }

    /// Throws the recording away and tries again.
    func recordAgain() async {
        guard recording != nil || step == .failed else { return }
        await removeSavedRecording()
        notice = nil
        elapsed = 0
        step = .ready
    }

    /// Ends the recording, if any, and removes everything it saved. Nothing is kept.
    func discard() async {
        if isRecording {
            end(because: .discard)
        }
        // A recording that was being saved has to finish before it can be removed.
        await saving?.value
        await removeSavedRecording()
    }

    private func end(because newReason: Reason) {
        guard isRecording else { return }
        reason = newReason
        recorder.stop()
    }

    private func recordingEnded(_ end: RecordingEnd, file: URL) {
        guard isRecording else { return }
        polling?.cancel()
        polling = nil
        let reason = reason
        self.reason = nil

        if reason == .discard || end == .failed {
            try? FileManager.default.removeItem(at: file)
            if end == .failed && reason != .discard {
                notice = String(localized: "Amphion couldn't record. Try again.")
                step = .failed
            } else {
                step = .ready
            }
            return
        }
        switch (reason, end) {
        case (.leftScreen, _): notice = String(localized: "Recording stopped because you left this screen.")
        case (_, .interrupted):
            notice = String(localized: "Recording stopped because a call or another app used the microphone.")
        case (nil, _):
            elapsed = SongLength.limit
            notice = String(
                localized: "Recording stopped at \(SongLength.text(SongLength.limit)), the longest song Amphion takes right now.")
        default: notice = nil
        }
        step = .saving
        saving = Task { [weak self] in await self?.save(file) }
    }

    private func save(_ file: URL) async {
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            let audio = try await makeStore().store(
                fileAt: file, songID: songID, longestAllowed: SongLength.longestAccepted)
            elapsed = audio.duration
            step = .recorded(audio)
        } catch {
            notice = String(localized: "Amphion couldn't save this recording. Try again.")
            step = .failed
        }
    }

    private func removeSavedRecording() async {
        // A file that can't be removed only takes up space, so it doesn't stop the user from moving on.
        try? await makeStore().delete(songID: songID)
        notice = nil
        if step != .explainer && step != .microphoneOff {
            step = .ready
        }
    }
}
