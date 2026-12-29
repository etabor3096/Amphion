# benchmark/

The accuracy benchmark (RC-10, RISK-01): the hand-checked reference tabs and the scoring harness. It runs offline on a
developer machine and is never deployed.

Belongs here: reference files in the RC-20 note format (`references/`), the manifest, the scoring code (`score.py`, P1-03)
and its tests, and the dated reports (`reports/`).

Does not belong here: the benchmark audio. It may be copyrighted, so it lives in private storage outside the repo
(OD-04, POLICY.md). Only reference tabs are committed. `.gitignore` blocks `benchmark/audio/`.

## What is here (P1-02)

| File | Holds |
| --- | --- |
| `manifest.json` | One entry per song: title, input type (`upload` or `mic`), instruments, tags (below), the private audio file name and its SHA-256, duration, where the file was cut from, the reference path, and `referenceStatus` |
| `manifest.schema.json` | The JSON Schema for the manifest. It caps `duration` at 245 s (RC-07) |
| `references/<id>.json` | The reference tab for one song, in the RC-20 format (`pipeline/rc20.schema.json`) |
| `check_references.py` | The schema check (below) |
| `tools/review.html` | The page for checking a reference by ear (below) |
| `tools/make_reference/` | Scripts that build a reference from a published tab or a pitch track, work out its chords, and check its timing (below) |
| `tests/` | Tests for the checker |

### The proof-of-concept set (3 songs, PoC amendment on #47)

| Song | Input | Parts in the reference |
| --- | --- | --- |
| Know Your Name | `mic` (Voice Memos recording) | guitar, bass |
| With Rob as My Witness | `mic` (Voice Memos recording of a bass alone) | bass only |
| Maple Syrup | `upload` (MP3) | guitar, bass |

The first update uses these 3 songs only. Elijah moved the rest of the 10-song set (RC-10) to the second update
(2026-11-21), so until then any G1 result from 3 songs is provisional (OQ-07).

**Where the notes come from.** All three references are `checked`: Elijah checked every part, notes and chords, by ear
against the recording (2026-11-21). How each one was made:

| Song | Made from | Notes |
| --- | --- | --- |
| Know Your Name | published tab | Guitar and bass transcribed from the published Songsterr tabs, bars 1 to 122 (the cut ends in bar 120) |
| Maple Syrup | published tab | Guitar and bass transcribed from the published Songsterr tabs, tab bars 1 to 85 (the cut ends in tab bar 77) |
| With Rob as My Witness | pitch tracking, then hand corrections | Bass found by pitch tracking the recording (librosa pYIN), not by the pipeline |

For the two published tabs, every bar's rhythm was read off the tab and checked to add up to a full bar (6 quarter beats
in Maple Syrup, 4 in Know Your Name), then the bars were lined up to the audio. Dead (X) notes are left out because they
have no pitch, and tied notes lengthen the note they continue instead of adding a new one. The timing was fitted to the
audio's note onsets (constant-Q spectrum), not to the pipeline's notes, so the pipeline gets no head start:

- Maple Syrup: bar 1 at 0.27 s, a steady 153 bpm. 85 to 88% of the reference notes land within 100 ms of a note the
  pipeline found with the same pitch class, against 50% or less when the reference is shifted by half a beat or a beat.
- Know Your Name: the phone recording starts just after the first chord, so bar 1 is at about -0.19 s and its opening
  chord is left out. Bars 1 to 17 are placed from two anchors read off the earlier pipeline draft's notes (the first B
  and A# notes at 0.77 s and 2.6 s, and the bass entry at bar 17, 23.9 s, which the onset fit also finds on its own at
  23.86 s); later bars follow the tab's tempo marks (156 to 164 bpm) and the onset fit. The fit is clear in
  the intro and verse; the strummed chorus (bars 57 to 96) repeats every beat, so there it only follows from the bars
  around it. The fit suggested bars 25 to 32 might sit about half a beat late, but Elijah listened to the whole song
  against the recording (2026-11-21) and it lines up fairly well, so it was left as it is.

With Rob as My Witness is a bass recording alone, so its reference has no guitar part. Its notes are the recording's
pitch track cut at onsets and pitch changes (median 0.198 s apart, the eighth note at 152 bpm); low-confidence blips, short
slides into a note and doubled attacks were removed. Its strings and frets are a choice (low frets, small hand moves),
because a recording does not say where a note was played.

Elijah then corrected the opening by hand in `review.html` (0 to 49 s: the first main riff, the first verse and the first
prechorus; 108 notes, saved with `"edited": true` and kept exactly as he made them). Each later section copies the
matching section he fixed (2026-11-21): the same position for each pitch; in verse 2 the first pass and the ending one
string up, as in verse 1; each main-riff ending as 3 F# then 2 G#; the tracker's F#3 and C#3 moved down an octave, split
notes joined and tiny low-confidence notes removed, as he did. Those notes keep `"edited": false`. The section from about
139 to 167 s does not repeat an earlier part; its notes use the same positions, and Elijah has since checked it by ear with the rest.

**Chords** (2026-11-21) are worked out from each reference's own notes by `tools/make_reference/chords_from_notes.py`,
not by the pipeline. Each half of a tab bar (Know Your Name, Maple Syrup) or every 2 beats (With Rob as My Witness) gets
the major or minor triad that best fits the notes sounding there, favouring the lowest note as the root and chords in
the key. In the tab songs a lone passing note keeps the chord before it. With Rob as My Witness is a bass part alone,
so its chords are mostly the bass note's triad in C# minor: a guide, not a transcription. Elijah checked them by ear with the notes (2026-11-21).

**Not changed:** the beat grids below. Maple Syrup is in 5/4 (Elijah, 2026-11-21) and its
reference keeps `beatsPerBar` 5. The Songsterr tab groups the same quarter notes into bars of 6, so its bar numbers
(in the table above and in the tab text) are the tab's, not the song's. The note times do not depend on bar lines,
so the notes are the same either way.

### Held-out songs (#119, 2026-12-01)

Songs added after the pipeline was tuned. Each is scored once, untuned, before anything is changed for it; the report is
`reports/2026-12-01-held-out.md`. Their references are built from published tabs, never from pitch tracking.

| Song | Input | Parts in the reference | Made from | Status |
| --- | --- | --- | --- | --- |
| Earth Angel | `mic` (Voice Memos, Elijah on bass alone) | bass only | Songsterr bass tab, 104 bars, 3 beats a bar at 108 bpm (92 for the last 7 bars) | `from-published-tab`, not yet checked by ear |
| My Girl | `mic` (phone recording of the original record) | bass, and guitar (the lead and rhythm tabs merged into one part, added 2026-12-03) | Songsterr bass, lead and rhythm tabs, 81 bars, 4/4 at 105 bpm | `from-published-tab`, not yet checked by ear |
| La Jolla | `mic` (phone recording) | guitar only (the song has no bass) | Songsterr guitar tab, 106 bars, 4/4 at 121 bpm, tuning F A C G C E | `from-published-tab`, not yet checked by ear |
| Bleed The Freak | `upload` (the studio record) | bass, and guitar (the lead and acoustic tabs merged into one part, added 2026-12-03) | Songsterr bass, lead guitar and acoustic guitar tabs, 109 bars, 4/4, tuning D# G# C# F# (half step down); the tab's tempo marks (98, 100, 115) were replaced by tempos fitted to the audio section by section (96, 118.5, 97.5, 116 bpm), so the reference's `bpm` is 118.5, the chorus tempo. Timing refitted 2026-12-26: bars 7 to 11 had been 0.5 to 0.7 s late, and the song drifted to 2.7 s late from bar 69 on | `from-published-tab`, not yet checked by ear |
| What You Know | `upload` (the studio record) | bass, and guitar (guitar 1, chords with capo 9, and guitar 2, the lead, merged into one part, added 2026-12-03) | Songsterr bass and two guitar tabs, 107 bars, 4/4 at 138 bpm, standard tuning | `from-published-tab`, not yet checked by ear |

The tab text can carry `tuning` and `capo` lines for a song that is not in standard tuning (see the top of `tabtext.py`); the reference then keeps the sounding pitch. A config's `local_range` (default 0.15 s) is how far each bar may move from the global fit: My Girl uses 0.4, chosen after `agreement.py` (which reads the pipeline's notes) showed sections half a beat off, so that setting leaned on the pipeline's output; the report says so. A fit whose score is flat across start offsets (Blood Stains) is not trusted: leave the song out rather than guess.

A config's `attack_bars` (Bleed The Freak uses 4) adds a last step that moves each bar by up to 80 ms onto the audio's attacks. The
main fit compares pitches, whose windows for low notes are over 100 ms long, so it can be right to the beat and still miss the scorer's
50 ms window. It reads only the audio. It is off by default, so the other references still rebuild as committed. Fit each section's tempo
from a part that plays in it: Bleed's bass rests in bars 68 to 75, and fitting that section from the bass alone made the rest of the song late.

`tools/make_reference/grid_from_timing.py` puts the beat grid on the tab's fitted bars (a bar split into
`--beats-per-bar` parts), for a song where no beat tracker is used. Earth Angel's tab text and timing are kept with the
audio, like the other tabs.

### Tags (#203)

Each manifest entry can carry `guitarType` (`acoustic`, `electric`, `none`), `tone` (`clean`, `crunch`, `distorted`), `mix` (`solo`: one
instrument is all or nearly all of the recording, or `band`) and `split` (`tuning` or `held-out`). `score.py` totals by each one.
**The guitar types and tones are drafts, not yet confirmed by ear.** Bleed The Freak has an acoustic guitar as well as the
distorted lead, and is tagged by its lead.

`tuning` gives the open strings, thickest first, of an instrument that is not in standard tuning, as its published tab says. It is what
a user would tell the app (#225). `score.py` does not use it: pass it to the pipeline to measure a run where the user gave the tuning,
and say so in the report.

### Key, tempo, time and tuning (given by Elijah, 2026-11-20)

| Song | Key | `bpm` in the reference | Other tempo levels | Time | Tuning |
| --- | --- | --- | --- | --- | --- |
| Know Your Name | B major | 80 | 160 (double time) | 4/4 | standard (E A D G B E), 0 cents |
| Maple Syrup | D major | 153 | 77 (half time), 306 (double time) | 5/4 | standard, 0 cents |
| With Rob as My Witness | C# minor | 152 | | 4/4 | standard, 0 cents |

`beats` and `downbeats` follow the `bpm` level above (one beat per `bpm` tick), so a chord-per-beat score (RC-10) counts
beats at that level. I rebuilt them by re-running madmom's beat tracker limited to that tempo and bar length, so the grid
is still the tracker's guess and its start position is **not** checked by ear.

### The audio (private)

The three songs are each longer than the old 3-minute limit (RC-07 is now 4:05), so the benchmark still uses the first 179.9 s of each,
cut without re-encoding (`ffmpeg -t 179.9 -c copy -map_metadata -1`). The cuts live in `benchmark/audio/trimmed/` on the
machine that has the audio (gitignored). The manifest records each cut file's SHA-256 and the SHA-256 of the full
original, so anyone with the audio can check they have the same files.

## Review a reference by ear

`tools/review.html` is a single page that plays a song and draws its reference as a scrolling tab, so a reference can be
checked and corrected without reading the JSON. Nothing is uploaded: the page runs in your browser and reads the two files
you pick.

1. Open `benchmark/tools/review.html` in Chrome or Safari (double-click it, or drag it into the browser).
2. Choose the **reference JSON** (`benchmark/references/<id>.json`) and its **audio** (the trimmed file from the manifest).
   The page warns if the audio's length does not match the reference.
3. Press **Play** (or the space bar). The orange line is the playhead; the big label is the chord at the playhead, with
   the bar and beat. Slow it to 0.5 or 0.75 for fast parts. **Click empty space to jump**; click a note or chord to select it.
4. To hear whether the transcription is right, turn the **Recording** slider to 0 and listen to the **Guitar notes**,
   **Bass notes** and **Chords** synth alone, or play them over the recording and listen for notes that clash.
5. Fix what is wrong in the right-hand panel: change a note's string and fret, delete a note, rename a chord or change its
   start and end, or add a note or chord at the playhead.
   To fix several notes at once, drag a box around them, or Shift-click or Command-click to add or remove one. Zoom out
   to box a longer stretch. Then set their string or fret (leave a box empty to keep each note's own), move them by
   semitones (or the up and down arrow keys), move them to another string at the same pitch, nudge them 20 ms earlier or
   later, or delete them. Every note you change is saved with `"edited": true`, so it is clear which notes were fixed by
   hand.
6. **Download corrected JSON**, save it over the file in `benchmark/references/`, and run the check below.

To skip the file pickers, serve a folder that holds `review.html`, `references/` and the audio, and open
`review.html?ref=references/<id>.json&audio=audio/<file>`. The page then loads both files from that local server.

It shows only what the reference says. It does not move the beat grid; if the bar lines sit in the wrong place, say so and
the grid is rebuilt.

## Build a reference from a published tab or a pitch track

`tools/make_reference/` holds the scripts that made the current references. Use them for a new song, or to rebuild
one after fixing its tab text. Run them from the repo root with a Python that has `librosa` (the pipeline virtualenv)
and, for the stitcher only, `opencv-python`. Each script's top comment gives the full details.

**A published tab works only if it was written for this exact recording.** A different take, a live version or a cover
will not line up. For a recording of your own playing, use the pitch track instead.

From a published tab:

1. Screen-record the tab scrolling, then turn the recording into pages:
   `python benchmark/tools/make_reference/stitch_video.py tab.mov /tmp/pages/<id>-guitar`.
   Where bars look missing or doubled, check the page against the recording.
2. Write the tab out as text, one line per bar, following the format at the top of `tabtext.py`. Save it as
   `benchmark/audio/tabs/<id>.guitar.txt` and `<id>.bass.txt`. Tab text is copied from a published tab, so it stays
   in private storage with the audio (gitignored), like the audio.
3. Check that every bar adds up:
   `python benchmark/tools/make_reference/tabtext.py benchmark/audio/tabs/<id>.guitar.txt guitar 4`.
   The last number is the beats per bar. Any bar it lists has a wrong duration.
4. Copy a config in `tools/make_reference/configs/` and set its `bpm` and `offset_range`. Keep `offset_range`
   narrow, around where bar 1 starts: a wide range can lock on a beat early or late. Then build:
   `python benchmark/tools/make_reference/from_tab.py benchmark/tools/make_reference/configs/<id>.json --audio-dir benchmark/audio/trimmed --tabs-dir benchmark/audio/tabs`.
   This overwrites the reference's guitar and bass notes and leaves everything else alone.
5. Check the timing against the pipeline's notes for the same audio:
   `python benchmark/tools/make_reference/agreement.py benchmark/references/<id>.json result.json --bpm <bpm> --by-section benchmark/audio/tabs/<id>.timing.json`.
   A good fit peaks clearly at a shift of 0. A section with no clear peak, or a peak somewhere else, needs a listen in
   `review.html`. If the start is wrong, pin bars to times you have heard with `anchors` in the config.
6. Set `referenceStatus` to `from-published-tab`, then run the check below.

From a pitch track (a bass recording alone):

```bash
python benchmark/tools/make_reference/from_pitch_track.py <id> --audio-dir benchmark/audio/trimmed --allowed "C# D# E F# G# A B"
```

`--allowed` lists the pitch classes the song uses. With Rob as My Witness used `"C C# D D# E F# G# A B"`. Set
`referenceStatus` to `draft-from-pitch-tracking`.

Chords, after the notes are in:

```bash
python benchmark/tools/make_reference/chords_from_notes.py <id> --timing benchmark/audio/tabs/<id>.timing.json --splits 2 --min-tones 2   # tab songs
python benchmark/tools/make_reference/chords_from_notes.py <id> --beats-per-window 2                                                    # a bass part alone
```

To check the tools still give the committed references, build into a scratch file with `--out /tmp/<id>.json`, then
`diff` it against `references/<id>.json`. For all three songs they are identical.

## Score the pipeline (P1-03)

`score.py` grades the pipeline's tabs against the references and writes `reports/<date>.md`. Run from the repo root with
the pipeline virtualenv active (`mir-eval` is in `pipeline/requirements.txt`):

```bash
python -m amphion_pipeline benchmark/audio/trimmed/maple-syrup.mp3 -o /tmp/results/maple-syrup.json   # once per manifest song
python benchmark/score.py --results-dir /tmp/results            # writes benchmark/reports/<today>.md
python benchmark/score.py --self-test                           # each reference against itself: 100% on all but Playable
```

`--results-dir` holds one `<song id>.json` per manifest song, as the pipeline wrote it. The scorer stops with an error if
one is missing, is not valid RC-20, or was made from a different audio file than the manifest's (`audioSha256`).

| Metric | How it is scored |
| --- | --- |
| Note precision, recall, F-measure | mir_eval matches a detected note to a reference note when the pitch is equal and the start is within 50 ms (RC-10). Note ends are not scored. Guitar and bass are scored separately, with totals for uploads and for mic recordings |
| String and fret accuracy | Over the matched notes only, so it is separate from note detection: share on the right string, on the right fret, and on both |
| Playable (#202) | Over all detected notes, no reference needed: share at most 4 frets from every note that starts within 250 ms, on a string that is not still ringing. Low on a reference that merges two guitars (What You Know scores 19% against itself), because two players made it |
| Near position (#202) | Over the matched notes: share at most 4 frets from the reference's fret, on any string. A different but reachable position counts |
| Fret offset (#202) | Matched notes on the right string: the most common fret difference, for the song and for each string. The same offset on every string points to a capo or a song tuned down; different offsets on some strings point to an alternate tuning |
| Chord accuracy | The share of the reference's beats (its `beats` list) where the pipeline's chord is the reference's chord. A beat with no reference chord is not counted. A beat where the pipeline has no chord is wrong. A# and Bb are the same chord; C and Cm are not |

The report also totals the note scores by each of the manifest's tags.

A part the song has but the pipeline did not find (`null`) scores zero, it is not skipped. Totals add up the counts of
every song in the group, then divide. The 50 ms window is a constant in `score.py` and the RISK-01 bars are not in it:
neither changes without the G1 decision record (A9). The report does not decide G1 (P1-06).

## Tuning (P1-06, 2026-11-21)

The first real scores (3 songs, before any tuning) and the same run after tuning, both end to end from the audio with
`benchmark/score.py`. Tuning used the 3 proof-of-concept songs, so every "after" number is **in-sample**: treat it as
evidence the changes help, not as a forecast. The 7 songs added in the second update should be kept out of any further tuning.

| Metric | Before | After |
| --- | ---: | ---: |
| Guitar note F, uploads / mic | 58.6% / 18.5% | 58.6% / 18.5% (unchanged) |
| Bass note F, uploads / mic | 37.9% / 8.0% | **72.0% / 16.1%** |
| Guitar string and fret, uploads / mic | 32.0% / 95.2% | 32.0% / 95.2% (unchanged) |
| Bass string and fret, uploads / mic | 8.0% / 21.0% | **96.8% / 36.6%** |
| Chord accuracy, all / uploads / mic | 58.1% / 77.5% / 44.9% | **59.7% / 79.7% / 46.1%** |

What changed, and what was tried and rejected:

* **Bass notes now come from pYIN pitch tracking, not Basic Pitch** (`pipeline/amphion_pipeline/bass_notes.py`). On the phone
  recordings the bass stem's fundamental is 5 to 10 times weaker than its 2nd and 3rd harmonics, so Basic Pitch reported the
  harmonic: detections 12, 19 or 24 semitones above the reference (median detected pitch 45 against a reference 30 on Know
  Your Name). Thresholds cannot fix that. Tracking on the two songs with a published tab (With Rob as My Witness is left out
  of the choice: its reference came from pYIN, so it would reward the same method): Maple Syrup 37% to 63%, Know Your Name
  3.7% to 13.7% before any tuning of the pYIN settings. Settings were tuned on one song and tested on the other, both ways,
  and gained both times (Maple 62.7% to 71.1%, Know 13.8% to 15.6%); the values chosen sit in a flat range (all neighbours
  within 0.42 to 0.44 macro F).
* **Bass strings and frets use their own weights** (`BASS_WEIGHTS`, plus two new optional weights, `thick_string_bonus` and
  `string_change`). Published bass tabs stay on the low strings in position, not on the open string above. Scored on the
  reference pitches with positions removed (`tools/tune_tab_weights.py`): Maple Syrup 13% to 89%, Know Your Name 66% to 90%;
  tuned on one song alone, the other still rose from 13% to 69%. 51 of 160 settings reach 80% on both songs, and the one
  chosen is in the middle of them. With Rob's bass strings went **down** (25% to 7%): its strings are a low-fret guess made
  for the reference, not a tab, so that number says nothing about the pipeline.
* **Guitar weights did not change.** The remaining misses on Maple Syrup's guitar are the same pitches in a different shape:
  the reference plays A major as a barre chord at the 5th fret, the pipeline as the open A chord. Both are right, no audio
  can tell them apart, and the open shape is the beginner-friendly one (DD-15). No weight helped one song without costing the
  other.
* **Chords use the song without drums and vocals** (bass + guitar + piano + "other" parts, in memory only). Better on all
  three songs (+2.0, +2.6 and +0.5 points).
* **Rejected, no gain on guitar:** Basic Pitch thresholds (best 39.5% against 38.4%, inside noise), minimum note length,
  the Melodia setting, a confidence floor, removing harmonic "ghost" notes (hurt: real chord tones sit at those intervals),
  a timing shift (+10 ms gave +1 point), and Basic Pitch on the guitar+other or the full mix (no better than the guitar part).

**Read this before trusting the mic numbers.** Maple Syrup (an upload) has 85% of its same-pitch detections within 50 ms of
the reference, so its misses are real. Know Your Name (a phone recording) has only 43% within 50 ms and a spread of about
+-130 ms: a person playing with natural timing against a reference laid on the tab's rhythm grid. Even re-timing the
reference to the performance in 10-second windows moves its guitar F only from 18.3% to 21.5%, so detection is still weak
there, but the benchmark cannot score that song to the 50 ms window fairly until its note times are re-checked against the
recording (`tools/review.html` can nudge them). The G1 mic result (RISK-01) should wait for that.

Not changed: the 50 ms window, the RISK-01 bars, the scorer, the RC-20 format. Nothing here makes the G1 decision (P1-06).

### Second round: tools that need no training of our own (P1-06)

Each idea was scored on the cached Demucs stems of the 2 songs with a published guitar tab (guitar note F-measure, baseline
38.4%), then the one that helped was run end to end. Same in-sample caveat as above.

| Idea | Guitar F | Verdict |
| --- | ---: | --- |
| Move each note start onto madmom's nearest onset (within 120 ms) | **41.4%** | Adopted (`onsets.py`). Better on both songs and flat across thresholds 0.1 to 0.3 and windows 120 to 150 ms. The references were fitted to audio onsets (above), so some of the gain may come from how they were built |
| Correct the audio by the estimated tuning offset (clean resample) | Know Your Name +1.1 points, Maple Syrup 0 (its estimate is 0 cents) | Not adopted: one song, inside noise; the estimate is only good to about 10 cents |
| Run Basic Pitch on 3 to 13 pitch-shifted and delayed copies and keep notes most copies agree on | 38.1% at best | Not adopted: no gain for 3 to 13 times the work |
| Drop short chords | 59.2% to 58.6% chord macro, worse | Not adopted |
| Fill "no chord" gaps with the previous chord | +1.1 points of chord macro (59.3% to 60.4%) | Not adopted: `pipeline/README.md` says no-chord stretches are left out, and the references chord almost every beat |
| Chordino (classical chord detector) | not tested | The `chord-extractor` wrapper ships a Linux x86-64 plugin, so it does not run on this Mac, and NNLS-Chroma is GPL. Needs Elijah's call (A10, licence) before it is worth building |

End to end (3 songs, bass and chords identical to the first round):

| Metric | First round | With onset snapping |
| --- | ---: | ---: |
| Guitar note F, uploads / mic | 58.6% / 18.5% | **62.4% / 20.4%** |
| Guitar string and fret of matched notes, uploads / mic | 32.0% / 95.2% | 33.6% / 92.7% |

The string and fret share is a share of the matched notes, and more notes now match, so the mic figure can dip while the
number of correct notes rises (210 to 232 matched).

### A bass recorded alone (2026-11-29)

With Rob as My Witness is a bass and nothing else, yet separation put 34% of its energy in the guitar part. Bass note
F-measure on that song by what the bass note finder was given:

| Input | With Rob | Know Your Name (full band) | Maple Syrup (full band) |
| --- | ---: | ---: | ---: |
| `htdemucs_6s` bass part (before) | 16.4% | 15.7% | 72.0% |
| `htdemucs` bass part | 49.1% | 8.3% | 66.5% |
| `htdemucs_ft` bass part | 49.0% | 14.6% | 71.9% |
| `htdemucs_6s` bass + guitar parts | 75.8% | 17.7% | 40.2% |
| The recording itself | 85.1% | 8.3% | 31.6% |

So the pipeline uses the recording itself only when it is a bass alone. The share of energy above 400 Hz was 0.1% to
0.4% on With Rob (the whole song and each 30 s window) and 3.1% or more on every 30 s window of the two band songs and
on guitar-only and guitar-with-bass cuts made from their separated parts. Synthetic bass reached 0.7%. The limit is 1.5%.

**What 85.1% does not show.** With Rob's reference started as a pYIN track of the recording itself, cut into notes
almost the same way as `bass_notes.py`, and was then corrected and checked by ear. Reading the recording itself
therefore has a head start, and the real accuracy is probably lower by an unknown amount. The two other separators
above also read notes with pYIN and reached only 49%, but that does not remove the bias. A test on synthetic bass with
exactly known notes (5 cases finished) scored 98% to 100% both with and without separation: skipping separation did no
harm, but the synthetic sound did not reproduce the loss, so it does not confirm the gain. The real test is a new solo
bass recording whose reference is made without pitch tracking.

**Full-band phone recordings did not improve.** On Know Your Name, other separator parts and the raw recording as
input to the note finders moved guitar F between 19.1% and 23.7%. The best (guitar + bass parts) lost 4 points on
Maple Syrup, so it was not adopted. At a 200 ms window (a diagnostic only; the scored window stays 50 ms) guitar rises
from 20.5% to 39.8%, and to 48.9% if wrong octaves also count: timing explains part of the low score, but about half
the notes are still not found.

## Calibrate the low-confidence flags (P6-01, OQ-01)

`calibrate_confidence.py` measures how often a "?" marker lands on a wrong note or chord, using the same match rules as
`score.py`, and applies the rule that chose the thresholds in `pipeline/confidence.json`
(`docs/decisions/OQ-01-confidence-thresholds.md`). It uses the tuning songs only; `--held-out` scores the held-out songs at
the configured values and is not used to choose them.

```bash
python benchmark/calibrate_confidence.py --results-dir /tmp/results             # tuning songs: tables and what the rule picks
python benchmark/calibrate_confidence.py --results-dir /tmp/results --held-out  # held-out songs, at the configured values
```

The first report is `reports/2026-12-10-confidence.md`.

## Why notes are wrong or missed (#210)

`tools/note_errors.py` gives every wrong and every missed note one cause: a near miss in time, an overtone, another octave, a different pitch, or
nothing there. It uses `score.py`'s matches and changes no score. First report: `reports/2026-12-26-note-errors.md`.

```bash
python benchmark/tools/note_errors.py --results-dir /tmp/results --out benchmark/reports/<date>-note-errors.md
```

## The ceiling of the string and fret step (#208)

`tools/tab_ceiling.py` gives the assigner the reference's own notes, in standard and in the song's true tuning, to show how much of the string and fret
error is its own. It needs no audio. First report: `reports/2026-12-26-tab-ceiling.md`.

```bash
python benchmark/tools/tab_ceiling.py --results-dir /tmp/results --out benchmark/reports/<date>-tab-ceiling.md
```

## What separation costs (#209)

`tools/separation_loss.py` runs the guitar note stage on the separated guitar, on the song without drums and vocals, and on the full mix, and scores each.
It needs the private audio. First report: `reports/2026-12-26-separation-loss.md`.

## Check the references

Run from the repo root, with the pipeline's Python 3.10 virtualenv active (setup in `pipeline/README.md`):

```bash
python benchmark/check_references.py --min-songs 3     # the proof-of-concept set
python benchmark/check_references.py                   # the full set: needs 10 songs, so it fails until there are 10
python benchmark/check_references.py --min-songs 3 --audio-dir benchmark/audio/trimmed    # also re-hash the private audio
python -m pytest benchmark/                            # the checker's, the tab parser's and the scorer's tests
```

It checks that the manifest and each reference follow their schemas; that each reference's `audioSha256` and `duration`
match its manifest entry; that a part is null in the reference exactly when it is not in `instruments`; and that no
reference file is missing or unlisted. It also fails any entry marked `draft-from-pipeline`: a reference written from the
pipeline's own output would score the pipeline against itself. That rule reads the `referenceStatus` label, so it only
works if the label is honest. The checker **cannot** tell whether a reference is correct. That is the by-ear check.

On PRs into `dev`, the `python-tests` check (`.github/workflows/python-tests.yml`) runs this checker with `--min-songs 3`,
the scorer's self-test and the pipeline and benchmark tests whenever `pipeline/`, `benchmark/` or the workflow changes.
