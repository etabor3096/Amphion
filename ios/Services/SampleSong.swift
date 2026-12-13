#if DEBUG
    import Foundation

    /// An original riff with its exact tab, so the Song screen can be built and checked without the cloud. Debug builds
    /// only; the files in `Sample/` are left out of Release builds. Made by `ios/tools/make_sample_song.py`.
    enum SampleSong {
        static let songID = "sample-riff"

        /// Puts the sample's audio into the local store, as if it had been recorded or imported.
        static func installAudio(for id: String, into store: LocalAudioStore, from bundle: Bundle = .main) async {
            // For UI tests of a song whose audio is on another phone.
            if id == songID, ProcessInfo.processInfo.arguments.contains("-uitest-missing-audio") {
                try? await store.delete(songID: id)
                return
            }
            guard id == songID, let audio = bundle.url(forResource: "sample-song", withExtension: "m4a"),
                let expected = load(from: bundle)?.data.audioSha256,
                await !store.matches(songID: id, sha256: expected)
            else { return }
            try? await store.delete(songID: id)
            _ = try? await store.store(fileAt: audio, songID: id)
        }

        /// Added yesterday, so its card reads like a real song's.
        private static var sampleDate: Date {
            let today = Calendar.current.startOfDay(for: Date())
            return Calendar.current.date(byAdding: .hour, value: -12, to: today) ?? today
        }

        static func load(from bundle: Bundle = .main) -> ReadySong? {
            guard let url = bundle.url(forResource: "sample-song", withExtension: "json"),
                let json = try? Data(contentsOf: url),
                var data = try? TabData.decode(json)
            else { return nil }
            // For UI tests of a song with no bass part.
            if ProcessInfo.processInfo.arguments.contains("-uitest-no-bass") { data.bass = nil }
            // For UI tests of a value that could not be found.
            if ProcessInfo.processInfo.arguments.contains("-uitest-no-key") { data.key = nil }
            // For UI tests of the "?" markers (P6-02). The sample has three unsure guitar notes; this adds an unsure
            // chord name, bar 2's Em.
            if ProcessInfo.processInfo.arguments.contains("-uitest-unsure-chord"), data.chords.count > 1 {
                data.chords[1].confidence = 0.5
            }
            // For UI tests of a song with nothing to check.
            if ProcessInfo.processInfo.arguments.contains("-uitest-no-flags") {
                func sure(_ tab: InstrumentTab?) -> InstrumentTab? {
                    tab.map { tab in
                        InstrumentTab(notes: tab.notes.map { note in
                            var note = note
                            note.confidence = 0.9
                            return note
                        })
                    }
                }
                data.guitar = sure(data.guitar)
                data.bass = sure(data.bass)
            }
            let song = Song(
                id: songID, title: "Sample riff", artist: "Debug builds only", status: .ready,
                duration: data.duration, audioSha256: data.audioSha256, createdAt: sampleDate, key: data.key,
                bpm: data.bpm, flaggedCount: data.flaggedCount
            )
            return ReadySong(song: song, data: data)
        }
    }
#endif
