import Foundation
import UniformTypeIdentifiers

/// The audio file types Amphion accepts (RC-07).
enum AudioFileType: String, CaseIterable, Sendable {
    case mp3, m4a, wav

    /// `nil` for any other extension.
    init?(fileExtension: String) {
        self.init(rawValue: fileExtension.lowercased())
    }

    /// What the file picker is filtered to. MPEG-4 audio also covers types such as M4B, so the extension is checked
    /// again after a file is picked.
    var contentType: UTType {
        switch self {
        case .mp3: .mp3
        case .m4a: .mpeg4Audio
        case .wav: .wav
        }
    }
}

/// The longest song Amphion accepts (RC-07).
enum SongLength {
    static let limit: TimeInterval = 245
    /// MP3 encoders pad the audio, so a 4:05 song can read slightly long. With LAME and ffmpeg at five MP3 sample rates
    /// from 8 to 48 kHz and no length header, the longest 4:05 file read 245.16 s (at 8 kHz; 245.029 s at 44.1 kHz). The
    /// padding grows a little with length (a 3:00 file read 180.144 s), so the allowance is 0.2 s. Other encoders weren't
    /// measured. Whatever checks the length again after upload has to allow the same.
    static let encoderPadding: TimeInterval = 0.2
    static let longestAccepted = limit + encoderPadding

    /// Where playback is, counting whole seconds that have passed.
    static func clock(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds))
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }

    /// Minutes and seconds, such as "2:05".
    static func text(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        return "\(whole / 60):" + String(format: "%02d", whole % 60)
    }
}

/// Why a picked file was not added.
enum AudioImportError: Error, Equatable {
    /// Not an MP3, M4A or WAV file, or its contents are not what its name says, or AVFoundation finds no audio in it.
    /// The audio isn't decoded all the way through, so damage further in isn't found here.
    case unsupportedType
    case tooLong(duration: TimeInterval)
    /// The file couldn't be read or saved. This says nothing about whether it is a supported file.
    case couldNotAdd

    /// What the user sees. A rejected file's message names the accepted types and the limit (US-05, `POLICY.md`).
    var message: String {
        switch self {
        case .unsupportedType:
            return String(localized: "Amphion can't open this file. Try an MP3, M4A, or WAV up to 4:05.")
        case .tooLong(let duration):
            // A rejected song is over the limit, so it is never shown as 4:05.
            let shown = SongLength.text(max(duration, SongLength.limit + 1))
            return String(
                localized: "This song is \(shown). Amphion can take songs up to 4:05 right now. Choose a shorter MP3, M4A, or WAV.")
        case .couldNotAdd:
            return String(localized: "Amphion couldn't add this file. Try choosing it again.")
        }
    }
}
