# OQ-01: the low-confidence thresholds for notes and chord names

**Proposed by the dev agent on 2026-12-10 (Issue #79, P6-01). Approved by Elijah on 2026-12-12: note 0.4, chord
0.75.** The values are in `pipeline/confidence.json`. The full tables are in
`benchmark/reports/2026-12-10-confidence.md`.

| Threshold | Value | A note or chord is marked "?" when |
| --- | ---: | --- |
| `noteThreshold` (guitar and bass) | **0.55** (0.4 until 2026-12-28) | its `confidence` is below 0.55 and the user has not edited or confirmed it |
| `chordThreshold` | **0.75** | its `confidence` is below 0.75 and the user has not picked it |

**2026-12-28: note threshold 0.55, set by Elijah in chat "for now".** The new note models (`pipeline/README.md`) score their notes on another
scale, so 0.4 flagged too few of the wrong ones. All notes on the tuning songs, from `benchmark/reports/2026-12-28-confidence.md`:

| Note threshold | Notes flagged | Flags that were wrong notes | Wrong notes that were flagged |
| --- | ---: | ---: | ---: |
| 0.40 | 12.8% | 72.3% | 19.0% |
| **0.55** | **30.6%** | **67.1%** (uploads 68.6%, mic 66.3%) | **42.2%** |
| 0.65, what the rule below picks | 46.3% | 63.4% | 60.5% |

- **Bass flags are still weak:** 38.2% of them are wrong notes, and 17.6% on With Rob as My Witness.
- **Songs processed before the new models keep their old scores.** At 0.55 the app marks far more of their notes: 60.4% instead of 21.7% on the
  tuning songs. The app with 0.55 and the pipeline with the new models should go out together. The app cannot process a Ready song
  again; adding it again as a new song would give it new scores, without the user's edits.
- **Their Library card also falls behind.** The card shows the stored `flaggedCount`, counted at 0.4, while the Song screen marks notes at 0.55. So the
  screen can show more "?" marks than the card's "N notes to check", until the user's first edit rewrites the count. Not changed here.
- Know Your Name's bass comes from the pitch tracker, not the bass model. Without it the 0.55 row is 28.9%, 67.0% and 40.6%.

The rest of this record describes the first choice, made with Basic Pitch's scores.

## How it works

- **No schema change (A8).** A flag is not stored per note: it follows from the note's `confidence` (already in RC-20)
  and the threshold. The service counts the flagged notes and chords into the song's `flaggedCount` (already in
  `firebase/SCHEMA.md`) in the same update that sets Ready (`pipeline/function/results.py`).
- **One place for the values.** `pipeline/confidence.json` is read by the service and by the benchmark script. The app
  keeps a copy in `ios/Models/NoteEdits.swift` (`LowConfidence`), and two tests fail when the copies differ
  (`pipeline/tests/test_confidence_config.py` and `ios/AmphionTests/ConfidenceThresholdsTests.swift`).
- **Chords now have a confidence.** madmom's chord recognizer returned no score, so every chord had `confidence: null` and
  nothing could be flagged. `harmony.py` now runs forward-backward on the same madmom chord model and gives each chord
  the model's average probability of that chord over its frames. The chord names and times are exactly as before (a test
  checks this), so the chord accuracy does not change. A chord stored before this change still has null and is never
  flagged (the app already treats null that way).

## How the values were chosen

The rule, fixed before looking at the held-out songs and run by `benchmark/calibrate_confidence.py`: **the highest
threshold (in steps of 0.05) at which at least 60% of the flagged items were wrong, on the tuning songs pooled, and on
their uploads and their mic recordings separately.** "Mostly wrong" is the Issue's bar; 60% leaves a margin over a coin
flip, and asking it of both input types keeps one kind of recording from carrying the other. Taking the highest such
threshold flags as many wrong items as that precision allows.

A note is wrong when `score.py` does not match it (same pitch, start within 50 ms). A chord is judged per beat, as
`score.py` scores chords.

Tuning songs (the 3 the pipeline was tuned on: Know Your Name, With Rob as My Witness, Maple Syrup):

| | Threshold | Flagged | Precision (flagged that were wrong) | Recall (wrong that were flagged) | Wrong overall |
| --- | ---: | ---: | ---: | ---: | ---: |
| Notes, guitar and bass | 0.40 | 780 of 3590 (21.7%) | **62.6%** (uploads 62.9%, mic 62.4%) | 26.2% | 51.9% |
| Guitar notes | 0.40 | 542 of 2666 | 77.1% | 25.5% | 61.5% |
| Bass notes | 0.40 | 238 of 924 | 29.4% | 31.4% | 24.1% |
| Chords (beats) | 0.75 | 218 of 1016 (21.5%) | **60.6%** (uploads 65.0%, mic 60.1%) | 37.7% | 34.4% |

Held-out songs (5 songs never used for tuning or for this choice; references not checked by ear yet):

| | Threshold | Flagged | Precision | Recall | Wrong overall |
| --- | ---: | ---: | ---: | ---: | ---: |
| Notes, guitar and bass | 0.40 | 2251 of 6288 (35.8%) | **76.0%** (uploads 74.0%, mic 79.9%) | 39.6% | 68.6% |
| Guitar notes | 0.40 | 1664 of 5034 | 83.1% | 38.2% | 71.9% |
| Bass notes | 0.40 | 587 of 1254 | 55.7% | 47.1% | 55.4% |
| Chords (beats) | 0.75 | 268 of 1830 (14.6%) | **63.4%** (uploads 88.0%, mic 46.9%) | 19.8% | 46.9% |

## What Elijah should know before approving

- **How "the pipeline writes a flag per note and chord" is read.** The Issue's scope asks for a flag per item. Storing one
  would add a field to RC-20 (A8, your approval and a version bump). Instead every item's flag is its `confidence` against
  the configured threshold, which the app and the service compute the same way, and the service stores the song's count
  (`flaggedCount`). If you want a stored per-item field, say so and it becomes a schema change.

- **Bass confidence says almost nothing.** pYIN's voicing probability does not separate right bass notes from wrong ones:
  29.4% precision against 24.1% wrong overall on the tuning songs, and 55.7% against 55.4% on the held-out ones. On With
  Rob as My Witness, the flagged bass notes are mostly right ones (8% precision). The rule finds no bass threshold at all.
  Bass notes still share the 0.4 threshold because the app has one note threshold, so about a quarter to a half of bass
  notes get a "?" that tells the user little. Options: keep it (honest but noisy), or a follow-up Issue for a better bass
  note confidence (for example, how steady the pitch is through the note). That would need its own calibration.
- **Guitar flags help, but the lift is modest.** On the guitar-and-bass upload (Maple Syrup), 62.9% of flags are wrong
  against 42.4% of all notes. On songs the pipeline already gets mostly wrong (Know Your Name, Bleed The Freak, My Girl),
  precision is high mainly because most notes are wrong anyway. Recall is about a quarter on the tuning songs: most wrong
  notes are not flagged. A "?" means "check this", not "everything else is right".
- **The chord threshold sits on a plateau.** Precision is 59% to 62% everywhere from 0.65 to 0.85 on the tuning songs, so
  0.75 against 0.80 is close to noise (see "How many times the held-out songs were scored" in the report: a first run with
  slightly different chord scores picked 0.80). On held-out phone recordings chord flags were right only 46.9% of the time
  (Earth Angel 43.2%, La Jolla 50.0%).
- **Small sample.** 3 tuning songs, 1 of them an upload. The rule should be re-run (one command) when the full 10-song set
  and the by-ear checks of the held-out references are in.
- **Not done here.** The app does not yet lower `flaggedCount` when the user confirms or edits a flagged item (SCHEMA.md:
  "then app as the user confirms them"); "3 notes to check" (POLICY.md) will need that. The tab itself does not draw the
  "?" yet; the note and chord sheets do. Those belong to the P6 Issues that build the markers.

Not changed: the RC-20 format, the 50 ms window, the RISK-01 bars, the scorer, and every chord name and time.
