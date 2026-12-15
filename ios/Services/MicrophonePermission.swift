import AVFoundation

/// Whether Amphion may use the microphone.
enum MicrophoneAccess: Equatable, Sendable {
    /// The user hasn't been asked yet.
    case undetermined
    case granted
    /// The user said no. Only iPhone Settings can change it now.
    case denied
}

/// The microphone permission. A protocol, so tests can answer without the system prompt.
protocol MicrophonePermission: Sendable {
    var access: MicrophoneAccess { get }
    /// Shows the system prompt if the user hasn't been asked. Returns whether Amphion may now use the microphone.
    func request() async -> Bool
}

struct SystemMicrophonePermission: MicrophonePermission {
    var access: MicrophoneAccess {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .undetermined: .undetermined
        // `.denied`, and anything added later, is treated as no.
        default: .denied
        }
    }

    func request() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }
}
