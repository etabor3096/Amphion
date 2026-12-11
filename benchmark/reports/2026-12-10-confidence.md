# Low-confidence flags (P6-01, #79), 2026-12-10

How often a "?" marker lands on a note or chord that is actually wrong, for the thresholds proposed in
`pipeline/confidence.json` (note 0.4, chord 0.75). The choice and its reasons are in
`docs/decisions/OQ-01-confidence-thresholds.md`. Tables from `python benchmark/calibrate_confidence.py --results-dir <dir>`
(tuning songs) and `... --held-out` (held-out songs).

- Pipeline: `feat/79-confidence-thresholds` (dev at `af0929a`, plus the chord confidence this Issue adds). Every result
  used here is from the final code (Maple Syrup and Know Your Name were re-run; see the last section). The results are
  local and not committed (the audio is private, OD-04). The note, chord-name and beat scores match the earlier reports
  apart from one La Jolla guitar note (`2026-12-10.md`).
- **Wrong note:** `score.py` does not match it (no reference note with the same pitch starting within 50 ms). Wrong string
  or fret is shown on its own line, because the same pitch can be right in more than one place.
- **Wrong chord:** per reference beat, as `score.py` scores chords. Only beats where the pipeline shows a chord count here
  (a beat with no chord shown has nothing to flag).
- **Precision** is the share of flagged items that were wrong; **recall** the share of wrong items that were flagged. The
  line under each heading gives the share of items that were wrong at all: a flag chosen at random is right that often.
- **Tuning songs only** were used to choose (Know Your Name, With Rob as My Witness, Maple Syrup). The held-out songs were
  scored at the chosen values and never used to choose them. Their references are not checked by ear yet.

## Confidence flags, tuning songs

Songs: Know Your Name, With Rob as My Witness, Maple Syrup.

### Notes, guitar and bass together: note threshold 0.4

3590 items, 1862 wrong (51.9%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0.25 | 115 | 3.2% | 34.8% | 2.1% | 83.3% | 32.1% |
| 0.30 | 182 | 5.1% | 42.9% | 4.2% | 73.9% | 38.4% |
| 0.35 | 420 | 11.7% | 56.9% | 12.8% | 66.1% | 53.0% |
| **0.40** | **780** | **21.7%** | **62.6%** | **26.2%** | **62.9%** | **62.4%** |
| 0.45 | 1236 | 34.4% | 63.3% | 42.1% | 58.4% | 65.9% |
| 0.50 | 1713 | 47.7% | 61.4% | 56.4% | 51.9% | 66.8% |
| 0.55 | 2170 | 60.4% | 58.2% | 67.8% | 47.3% | 65.6% |

Per song at 0.4:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | mic | 1361 | 1097 | 382 | 83.8% | 29.2% |
| With Rob as My Witness | mic | 632 | 88 | 150 | 8.0% | 13.6% |
| Maple Syrup | upload | 1597 | 677 | 248 | 62.9% | 23.0% |

Also counting a matched note on another string or fret as wrong: 2771 wrong, precision 76.0%, recall 21.4%.

### Guitar notes: note threshold 0.4

2666 items, 1639 wrong (61.5%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0.25 | 0 | 0.0% | n/a | 0.0% | n/a | n/a |
| 0.30 | 32 | 1.2% | 84.4% | 1.6% | 71.4% | 94.4% |
| 0.35 | 230 | 8.6% | 77.0% | 10.8% | 65.1% | 87.6% |
| **0.40** | **542** | **20.3%** | **77.1%** | **25.5%** | **63.0%** | **87.3%** |
| 0.45 | 941 | 35.3% | 74.5% | 42.8% | 58.6% | 85.8% |
| 0.50 | 1355 | 50.8% | 70.7% | 58.5% | 53.0% | 84.1% |
| 0.55 | 1742 | 65.3% | 66.6% | 70.8% | 48.6% | 82.4% |

Per song at 0.4:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | mic | 1236 | 1004 | 315 | 87.3% | 27.4% |
| Maple Syrup | upload | 1430 | 635 | 227 | 63.0% | 22.5% |

Also counting a matched note on another string or fret as wrong: 2184 wrong, precision 85.8%, recall 21.3%.

### Bass notes: note threshold 0.4

924 items, 223 wrong (24.1%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0.25 | 115 | 12.4% | 34.8% | 17.9% | 83.3% | 32.1% |
| 0.30 | 150 | 16.2% | 34.0% | 22.9% | 77.8% | 31.2% |
| 0.35 | 190 | 20.6% | 32.6% | 27.8% | 73.3% | 29.1% |
| **0.40** | **238** | **25.8%** | **29.4%** | **31.4%** | **61.9%** | **26.3%** |
| 0.45 | 295 | 31.9% | 27.8% | 36.8% | 56.0% | 25.2% |
| 0.50 | 358 | 38.7% | 26.0% | 41.7% | 37.2% | 24.4% |
| 0.55 | 428 | 46.3% | 23.8% | 45.7% | 29.5% | 22.9% |

Per song at 0.4:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | mic | 125 | 93 | 67 | 67.2% | 48.4% |
| With Rob as My Witness | mic | 632 | 88 | 150 | 8.0% | 13.6% |
| Maple Syrup | upload | 167 | 42 | 21 | 61.9% | 31.0% |

Also counting a matched note on another string or fret as wrong: 587 wrong, precision 53.8%, recall 21.8%.

### Chords (beats with a chord shown): chord threshold 0.75

1016 items, 350 wrong (34.4%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0.60 | 80 | 7.9% | 63.7% | 14.6% | 54.5% | 65.2% |
| 0.65 | 132 | 13.0% | 59.1% | 22.3% | 54.5% | 59.5% |
| 0.70 | 169 | 16.6% | 61.5% | 29.7% | 56.2% | 62.1% |
| **0.75** | **218** | **21.5%** | **60.6%** | **37.7%** | **65.0%** | **60.1%** |
| 0.80 | 304 | 29.9% | 59.5% | 51.7% | 63.3% | 59.1% |
| 0.85 | 402 | 39.6% | 56.7% | 65.1% | 59.3% | 56.3% |
| 0.90 | 521 | 51.3% | 53.6% | 79.7% | 41.7% | 56.9% |

Per song at 0.75:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | mic | 199 | 56 | 18 | 33.3% | 10.7% |
| With Rob as My Witness | mic | 367 | 205 | 180 | 62.8% | 55.1% |
| Maple Syrup | upload | 450 | 89 | 20 | 65.0% | 14.6% |

### What the rule picks

The highest threshold on the grid at which at least 60% of the flagged items were wrong, pooled and for the uploads and the mic recordings each, with at least 20 flagged:

- notes, guitar and bass together: 0.4
- guitar notes alone: 0.4
- bass notes alone: None
- chords: 0.75
## Confidence flags, held-out songs, scored once at the configured thresholds

Songs: Earth Angel, My Girl, La Jolla, Bleed The Freak, What You Know.

### Notes, guitar and bass together: note threshold 0.4

6288 items, 4316 wrong (68.6%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **0.40** | **2251** | **35.8%** | **76.0%** | **39.6%** | **74.0%** | **79.9%** |

Per song at 0.4:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Earth Angel | mic | 322 | 143 | 100 | 46.0% | 32.2% |
| My Girl | mic | 1072 | 877 | 340 | 89.1% | 34.5% |
| La Jolla | mic | 1131 | 606 | 317 | 80.8% | 42.2% |
| Bleed The Freak | upload | 2143 | 1957 | 818 | 91.8% | 38.4% |
| What You Know | upload | 1620 | 733 | 676 | 52.4% | 48.3% |

Also counting a matched note on another string or fret as wrong: 5511 wrong, precision 88.1%, recall 36.0%.

### Guitar notes: note threshold 0.4

5034 items, 3621 wrong (71.9%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **0.40** | **1664** | **33.1%** | **83.1%** | **38.2%** | **81.9%** | **85.3%** |

Per song at 0.4:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| My Girl | mic | 947 | 800 | 294 | 90.1% | 33.1% |
| La Jolla | mic | 1131 | 606 | 317 | 80.8% | 42.2% |
| Bleed The Freak | upload | 1765 | 1656 | 673 | 94.4% | 38.3% |
| What You Know | upload | 1191 | 559 | 380 | 59.7% | 40.6% |

Also counting a matched note on another string or fret as wrong: 4622 wrong, precision 94.8%, recall 34.1%.

### Bass notes: note threshold 0.4

1254 items, 695 wrong (55.4%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **0.40** | **587** | **46.8%** | **55.7%** | **47.1%** | **55.1%** | **57.5%** |

Per song at 0.4:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Earth Angel | mic | 322 | 143 | 100 | 46.0% | 32.2% |
| My Girl | mic | 125 | 77 | 46 | 82.6% | 49.4% |
| Bleed The Freak | upload | 378 | 301 | 145 | 80.0% | 38.5% |
| What You Know | upload | 429 | 174 | 296 | 42.9% | 73.0% |

Also counting a matched note on another string or fret as wrong: 889 wrong, precision 69.3%, recall 45.8%.

### Chords (beats with a chord shown): chord threshold 0.75

1830 items, 858 wrong (46.9%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **0.75** | **268** | **14.6%** | **63.4%** | **19.8%** | **88.0%** | **46.9%** |

Per song at 0.75:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Earth Angel | mic | 283 | 131 | 125 | 43.2% | 41.2% |
| My Girl | mic | 278 | 94 | 23 | 65.2% | 16.0% |
| La Jolla | mic | 420 | 162 | 12 | 50.0% | 3.7% |
| Bleed The Freak | upload | 422 | 350 | 83 | 89.2% | 21.1% |
| What You Know | upload | 427 | 121 | 25 | 84.0% | 17.4% |

### How many times the held-out songs were scored

Twice for chords, once for notes. The first chord tables for Maple Syrup and Know Your Name came from a run whose chord
confidence was summed in 32-bit floats; it drifted by up to 0.064 from the final 64-bit code (the chord names, times and
every note were identical). On those numbers the rule picked 0.80, and the held-out songs were scored at 0.80 (365 beats
flagged, precision 61.9%: uploads 85.0%, mic 45.3%). Both songs were then re-run with the final code, the rule was run again
on the tuning songs alone and picked 0.75, and the held-out songs were scored at 0.75 (above). The held-out numbers played no
part in either choice: the rule reads only the tuning songs.
