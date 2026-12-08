#if DEBUG
    import Foundation

    /// An original riff with its exact tab, so the Song screen can be built and checked without the cloud. Debug builds
    /// only; the files in `Sample/` are left out of Release builds. Made by `ios/tools/make_sample_song.py`.
    enum SampleSong {
        static let songID = "sample-riff"

        static func load(from bundle: Bundle = .main) -> ReadySong? {
            guard let url = bundle.url(forResource: "sample-song", withExtension: "json"),
                let json = try? Data(contentsOf: url),
                var data = try? TabData.decode(json)
            else { return nil }
            // For UI tests of a song with no bass part.
            if ProcessInfo.processInfo.arguments.contains("-uitest-no-bass") { data.bass = nil }
            // For UI tests of a value that could not be found.
            if ProcessInfo.processInfo.arguments.contains("-uitest-no-key") { data.key = nil }
            let song = Song(
                id: songID, title: "Sample riff", artist: "Debug builds only", status: .ready,
                duration: data.duration, audioSha256: data.audioSha256, createdAt: .distantPast
            )
            return ReadySong(song: song, data: data)
        }
    }
#endif
