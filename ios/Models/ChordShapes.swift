/// Finger diagrams for the chord names above the tab (US-08, P5-10, OQ-06 decided 2026-12-12: the demo's popover).
/// Guitar shows one common shape for each of the 24 chords the app names (major and minor on each root). Bass shows
/// where the chord's root sits in the first five frets. Each diagram has a text alternative for VoiceOver (RC-12).
enum ChordShapes {
    /// Frets from the low E string (string 6) to the high e string (string 1). `nil` means "don't play this string".
    static let guitar: [String: [Int?]] = [
        "C": [nil, 3, 2, 0, 1, 0], "C#": [nil, 4, 6, 6, 6, 4], "D": [nil, nil, 0, 2, 3, 2],
        "D#": [nil, 6, 8, 8, 8, 6], "E": [0, 2, 2, 1, 0, 0], "F": [1, 3, 3, 2, 1, 1],
        "F#": [2, 4, 4, 3, 2, 2], "G": [3, 2, 0, 0, 0, 3], "G#": [4, 6, 6, 5, 4, 4],
        "A": [nil, 0, 2, 2, 2, 0], "A#": [nil, 1, 3, 3, 3, 1], "B": [nil, 2, 4, 4, 4, 2],
        "Cm": [nil, 3, 5, 5, 4, 3], "C#m": [nil, 4, 6, 6, 5, 4], "Dm": [nil, nil, 0, 2, 3, 1],
        "D#m": [nil, 6, 8, 8, 7, 6], "Em": [0, 2, 2, 0, 0, 0], "Fm": [1, 3, 3, 1, 1, 1],
        "F#m": [2, 4, 4, 2, 2, 2], "Gm": [3, 5, 5, 3, 3, 3], "G#m": [4, 6, 6, 4, 4, 4],
        "Am": [nil, 0, 2, 2, 1, 0], "A#m": [nil, 1, 3, 3, 2, 1], "Bm": [nil, 2, 4, 4, 3, 2],
    ]

    /// How many frets a diagram shows.
    static let fretsShown = 5

    /// A chord name split into its root's pitch class (0 = C) and whether it is minor. Flats become their sharp
    /// names, so "Bb" finds the "A#" shape. `nil` for anything that isn't a major or minor chord name.
    static func parse(_ name: String) -> (pitchClass: Int, minor: Bool)? {
        guard ChordNames.isAllowed(name), let letter = name.first,
            let natural = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11][String(letter)]
        else { return nil }
        var rest = name.dropFirst()
        var pitch = natural
        if rest.first == "#" { pitch += 1; rest = rest.dropFirst() }
        else if rest.first == "b" { pitch -= 1; rest = rest.dropFirst() }
        return ((pitch + 12) % 12, rest == "m")
    }

    /// The name used for the shape table: sharps only.
    static func sharpName(_ name: String) -> String? {
        guard let chord = parse(name) else { return nil }
        return ChordNames.roots[chord.pitchClass] + (chord.minor ? "m" : "")
    }

    /// "Bb" → "B flat major", "C#m" → "C sharp minor".
    static func spokenName(_ name: String) -> String {
        guard let chord = parse(name) else { return name }
        let root = TabLayout.spoken(chord: name.hasSuffix("m") ? String(name.dropLast()) : name)
        return chord.minor ? String(localized: "\(root) minor") : String(localized: "\(root) major")
    }

    /// One diagram: a fret for each string from the lowest-pitched string up (`nil` = don't play), and the fret the
    /// diagram starts at (1 = the nut is shown).
    struct Diagram: Equatable {
        let frets: [Int?]
        let firstFret: Int
        let description: String
        /// The text version of a guitar shape, one line a string from the lowest-pitched, for example "A string:
        /// fret 2". Empty for bass, whose description already says where to play.
        var fingering: [String] = []
    }

    static func diagram(for name: String, instrument: Instrument) -> Diagram? {
        switch instrument {
        case .guitar:
            guard let key = sharpName(name), let frets = guitar[key] else { return nil }
            let played = frets.compactMap { $0 }
            let fretted = played.filter { $0 > 0 }
            let low = fretted.min() ?? 1
            let firstFret = (fretted.max() ?? 0) > fretsShown ? low : 1
            let spoken = spokenName(name)
            let description =
                played.contains(0)
                ? String(localized: "\(spoken), open position") : String(localized: "\(spoken), barre chord at fret \(low)")
            // `stringNames` runs from the highest-pitched string; the shape from the lowest.
            let names = Instrument.guitar.stringNames.reversed()
            let fingering = zip(names, frets).map { name, fret in
                switch fret {
                case nil: String(localized: "\(name) string: don't play")
                case 0?: String(localized: "\(name) string: open")
                case let fret?: String(localized: "\(name) string: fret \(fret)")
                }
            }
            return Diagram(frets: frets, firstFret: firstFret, description: description, fingering: fingering)
        case .bass:
            let positions = bassRootPositions(name)
            guard !positions.isEmpty, let chord = parse(name) else { return nil }
            // Bass strings from the lowest: E, A, D, G (string numbers 4 to 1).
            let frets = [4, 3, 2, 1].map { string in positions.first { $0.string == string }?.fret }
            let names = Instrument.bass.stringNames
            let spots = positions
                .sorted { $0.string > $1.string }
                .map { spot in
                    let string = names[spot.string - 1]
                    return spot.fret == 0
                        ? String(localized: "\(string) string open") : String(localized: "\(string) string fret \(spot.fret)")
                }
                .joined(separator: String(localized: ", or "))
            let root = TabLayout.spoken(chord: ChordNames.roots[chord.pitchClass])
            return Diagram(
                frets: frets, firstFret: 1, description: String(localized: "\(spokenName(name)), bass note \(root): \(spots)"))
        }
    }

    /// Where the chord's root is on each bass string in frets 0 to 5. String 1 is G, 4 is E.
    static func bassRootPositions(_ name: String) -> [(string: Int, fret: Int)] {
        guard let chord = parse(name) else { return [] }
        let openPitches = [1: 7, 2: 2, 3: 9, 4: 4]  // G, D, A, E
        return [1, 2, 3, 4].compactMap { string in
            let fret = (chord.pitchClass - openPitches[string]! + 12) % 12
            return fret <= fretsShown ? (string, fret) : nil
        }
    }
}
