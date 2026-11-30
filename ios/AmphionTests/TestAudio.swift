import AVFoundation
import XCTest

/// Audio files generated for tests, so no recordings are kept in the repo.
enum TestAudio {
    /// A mono 16-bit WAV file holding a quiet ramp. A low `rate` keeps long files small.
    static func writeWAV(to url: URL, seconds: Double, rate: Int = 44_100) throws {
        let frames = Int((seconds * Double(rate)).rounded())
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        append(UInt32(36 + frames * 2))
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(UInt32(frames * 2))
        for frame in 0..<frames {
            append(Int16(frame % 200))
        }
        try data.write(to: url)
    }

    /// Silence encoded as AAC. The file is finished when this returns and `file` is released.
    static func writeAAC(to url: URL, seconds: Double) throws {
        let file = try AVAudioFile(
            forWriting: url,
            settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100.0, AVNumberOfChannelsKey: 1])
        // In pieces, so a long file doesn't need one large buffer.
        var remaining = Int((seconds * 44_100).rounded())
        while remaining > 0 {
            let frames = AVAudioFrameCount(min(remaining, 44_100))
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
            buffer.frameLength = frames
            try file.write(from: buffer)
            remaining -= Int(frames)
        }
    }

    /// A silent MP3 made of whole frames, because AVFoundation can't encode MP3. Each frame is MPEG-1 Layer III at
    /// 128 kbps, 44.1 kHz and mono: 1,152 samples in 417 bytes. All zeros after the header decodes to silence. Like an
    /// encoder, it rounds up to whole frames, and `extraFrames` adds more padding.
    static func writeMP3(to url: URL, seconds: Double, extraFrames: Int = 0) throws {
        var frame = Data([0xFF, 0xFB, 0x90, 0xC4])
        frame.append(Data(count: 417 - frame.count))
        let count = Int((seconds * 44_100 / 1_152).rounded(.up)) + extraFrames
        var data = Data(capacity: count * frame.count)
        for _ in 0..<count { data.append(frame) }
        try data.write(to: url)
    }
}
