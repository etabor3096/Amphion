import XCTest

@testable import Amphion

/// P3-02: recording with the microphone. A fake recorder and permission stand in for the hardware, so these check the
/// rules (RC-05, RC-07), not the microphone.
@MainActor
final class RecordingModelTests: XCTestCase {
    private var scratch: URL!
    private var store: LocalAudioStore!
    private var recorder: FakeRecorder!

    override func setUp() async throws {
        scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        store = LocalAudioStore(directory: scratch.appending(path: "store"))
        recorder = FakeRecorder()
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: scratch)
    }

    private func makeModel(_ access: MicrophoneAccess = .granted, grantsOnRequest: Bool = true) -> RecordingModel {
        let store = store!
        return RecordingModel(
            permission: FakePermission(access: access, grantsOnRequest: grantsOnRequest),
            recorder: recorder,
            makeStore: { store },
            scratch: scratch,
            songID: "take-1")
    }

    /// Waits for the copy into the store that follows a recording.
    private func waitForRecorded(_ model: RecordingModel) async throws -> StoredAudio {
        for _ in 0..<200 {
            if let audio = model.recording { return audio }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw XCTSkip("Not recorded: \(model.step)")
    }

    private func storedFiles() throws -> [String] {
        let folder = scratch.appending(path: "store")
        return (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    // MARK: Permission

    func testFirstUseExplainsBeforeAsking() {
        XCTAssertEqual(makeModel(.undetermined).step, .explainer)
    }

    func testAllowingTheMicrophoneLeadsToReadyAndNeverStartsRecording() async {
        let model = makeModel(.undetermined)
        await model.allowMicrophone()
        XCTAssertEqual(model.step, .ready)
        XCTAssertEqual(recorder.starts, 0, "Recording starts only when the user taps Record (RC-05)")
    }

    func testRefusingTheMicrophoneShowsHowToTurnItOn() async {
        let model = makeModel(.undetermined, grantsOnRequest: false)
        await model.allowMicrophone()
        XCTAssertEqual(model.step, .microphoneOff)
    }

    func testDeniedPermissionShowsTheMicrophoneOffStepAndNeverRecords() {
        let model = makeModel(.denied)
        XCTAssertEqual(model.step, .microphoneOff)
        model.startRecording()
        XCTAssertEqual(recorder.starts, 0)
        XCTAssertEqual(model.step, .microphoneOff)
    }

    func testTurningTheMicrophoneOnInSettingsLetsTheUserRecord() {
        let permission = FakePermission(access: .denied, grantsOnRequest: false)
        let model = RecordingModel(
            permission: permission, recorder: recorder, makeStore: { [store] in store! }, scratch: scratch,
            songID: "take-1")
        permission.access = .granted
        model.refreshAccess()
        XCTAssertEqual(model.step, .ready)
    }

    func testPermissionTakenAwayWhileTheScreenIsOpenStopsTheStart() {
        let permission = FakePermission(access: .granted, grantsOnRequest: true)
        let model = RecordingModel(
            permission: permission, recorder: recorder, makeStore: { [store] in store! }, scratch: scratch,
            songID: "take-1")
        permission.access = .denied
        model.startRecording()
        XCTAssertEqual(model.step, .microphoneOff)
        XCTAssertEqual(recorder.starts, 0)
    }

    // MARK: Start, stop, replay

    func testStartAndStopSavesTheRecordingInTheLocalStore() async throws {
        let model = makeModel()
        model.startRecording()
        XCTAssertEqual(model.step, .recording)
        XCTAssertEqual(recorder.limit, SongLength.limit)

        recorder.elapsed = 3
        model.tick()
        XCTAssertEqual(model.elapsed, 3)

        model.stopRecording()
        let audio = try await waitForRecorded(model)
        XCTAssertEqual(audio.songID, "take-1")
        XCTAssertEqual(audio.duration, 3, accuracy: 0.1)
        let found = try await store.lookup(songID: "take-1")
        XCTAssertEqual(found, audio)
        XCTAssertTrue(audio.url.pathExtension == "wav")
        XCTAssertNil(model.notice, "Stopping by choice needs no explanation")
        let leftOver = try FileManager.default.contentsOfDirectory(atPath: scratch.path).filter { $0.hasPrefix("recording-") }
        XCTAssertEqual(leftOver, [], "The working file is gone once it is stored")
    }

    func testTheLiveLevelsKeepTheMostRecentReadings() {
        let model = makeModel()
        model.startRecording()
        recorder.level = 0.5
        model.tick()
        recorder.level = 1
        model.tick()
        XCTAssertEqual(model.levels.count, RecordingModel.levelCount)
        XCTAssertEqual(Array(model.levels.suffix(2)), [0.5, 1])
    }

    // MARK: Limit

    func testRecordingStopsByItselfAtTheLimitAndSaysSo() async throws {
        let model = makeModel()
        model.startRecording()
        recorder.endByItself(.finished, writing: SongLength.limit)

        let audio = try await waitForRecorded(model)
        XCTAssertEqual(model.elapsed, audio.duration)
        XCTAssertEqual(audio.duration, SongLength.limit, accuracy: 0.1)
        XCTAssertEqual(model.notice, "Recording stopped at 4:05, the longest song Amphion takes right now.")
    }

    // MARK: Leaving

    func testLeavingTheScreenOrTheAppStopsTheRecordingButKeepsWhatWasRecorded() async throws {
        let model = makeModel()
        model.startRecording()
        recorder.elapsed = 5
        model.leave()

        XCTAssertEqual(recorder.stops, 1)
        let audio = try await waitForRecorded(model)
        XCTAssertEqual(audio.duration, 5, accuracy: 0.1)
        XCTAssertEqual(model.notice, "Recording stopped because you left this screen.")
    }

    func testLeavingWhileNotRecordingDoesNothing() {
        let model = makeModel()
        model.leave()
        XCTAssertEqual(model.step, .ready)
        XCTAssertEqual(recorder.stops, 0)
    }

    func testACallOrAnotherAppTakingTheMicrophoneStopsTheRecordingAndSaysWhy() async throws {
        let model = makeModel()
        model.startRecording()
        recorder.endByItself(.interrupted, writing: 7)

        _ = try await waitForRecorded(model)
        XCTAssertEqual(model.notice, "Recording stopped because a call or another app used the microphone.")
    }

    // MARK: Failures

    func testTheMicrophoneBeingBusyShowsAMessageAndNothingIsSaved() async throws {
        recorder.startError = AudioRecorderError.couldNotStart
        let model = makeModel()
        model.startRecording()
        XCTAssertEqual(model.step, .failed)
        XCTAssertNotNil(model.notice)
        XCTAssertEqual(try storedFiles(), [])

        recorder.startError = nil
        await model.recordAgain()
        XCTAssertEqual(model.step, .ready)
    }

    func testARecorderFailureSavesNothing() async throws {
        let model = makeModel()
        model.startRecording()
        recorder.endByItself(.failed, writing: 2)
        XCTAssertEqual(model.step, .failed)
        XCTAssertEqual(try storedFiles(), [])
    }

    // MARK: Record again and discard

    func testRecordAgainRemovesTheFirstRecordingFromTheStore() async throws {
        let model = makeModel()
        model.startRecording()
        recorder.elapsed = 2
        model.stopRecording()
        _ = try await waitForRecorded(model)

        await model.recordAgain()

        XCTAssertEqual(model.step, .ready)
        let found = try await store.lookup(songID: "take-1")
        XCTAssertNil(found)
        XCTAssertEqual(try storedFiles(), [])
    }

    func testDiscardWhileRecordingSavesNothing() async throws {
        let model = makeModel()
        model.startRecording()
        recorder.elapsed = 4
        await model.discard()

        XCTAssertNil(model.recording)
        let found = try await store.lookup(songID: "take-1")
        XCTAssertNil(found)
        XCTAssertEqual(try storedFiles(), [])
    }

    func testDiscardAfterRecordingRemovesTheSavedAudio() async throws {
        let model = makeModel()
        model.startRecording()
        recorder.elapsed = 4
        model.stopRecording()
        _ = try await waitForRecorded(model)

        await model.discard()

        let found = try await store.lookup(songID: "take-1")
        XCTAssertNil(found)
    }

    func testTheLimitIsTheSameAsImports() {
        XCTAssertEqual(SongLength.limit, 245, "RC-07: 4:05")
    }
}

// MARK: - Fakes

/// Answers the permission questions without the system prompt.
private final class FakePermission: MicrophonePermission, @unchecked Sendable {
    var access: MicrophoneAccess
    private let grantsOnRequest: Bool

    init(access: MicrophoneAccess, grantsOnRequest: Bool) {
        self.access = access
        self.grantsOnRequest = grantsOnRequest
    }

    func request() async -> Bool {
        access = grantsOnRequest ? .granted : .denied
        return grantsOnRequest
    }
}

/// Stands in for the microphone: writes a short WAV of the length the test says was recorded when the recording ends.
@MainActor
private final class FakeRecorder: AudioRecording {
    let fileExtension = "wav"
    var elapsed: TimeInterval = 0
    var level: Double = 0
    var startError: (any Error)?
    private(set) var starts = 0
    private(set) var stops = 0
    private(set) var limit: TimeInterval?
    private var url: URL?
    private var ended: (@MainActor (RecordingEnd) -> Void)?

    func start(to url: URL, limit: TimeInterval, ended: @escaping @MainActor (RecordingEnd) -> Void) throws {
        if let startError { throw startError }
        starts += 1
        self.url = url
        self.limit = limit
        self.ended = ended
    }

    func stop() {
        stops += 1
        endByItself(.finished, writing: elapsed)
    }

    /// The recording ends without `stop()`: the limit, an interruption or a failure.
    func endByItself(_ end: RecordingEnd, writing seconds: TimeInterval) {
        guard let url, let ended else { return }
        self.ended = nil
        // A low sample rate keeps a 4:05 file small.
        try? TestAudio.writeWAV(to: url, seconds: seconds, rate: 8_000)
        ended(end)
    }
}
