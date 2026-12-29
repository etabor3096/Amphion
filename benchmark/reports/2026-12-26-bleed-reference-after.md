# Benchmark report 2026-12-26

- Bleed The Freak scored against the reference refitted to the audio. Only the reference differs between the two reports, not the pipeline
- Results: the local run of all 8 songs made on 2026-12-26 at `d9e8d90` for `2026-12-26-speed.md`, not committed
- Songs scored: 8 (the full RC-10 set is 10)
- Note match: pitch equal and onset within 50 ms (mir_eval 0.8.2); note ends are not scored
- Totals pool the counts of every song in the group; they are not an average of the per-song percentages

## Note detection

| Song | Input | Part | Reference notes | Detected | Matched | Precision | Recall | F-measure |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | mic | guitar | 1039 | 1236 | 232 | 18.8% | 22.3% | 20.4% |
| Know Your Name | mic | bass | 283 | 125 | 32 | 25.6% | 11.3% | 15.7% |
| With Rob as My Witness | mic | bass | 646 | 632 | 544 | 86.1% | 84.2% | 85.1% |
| Maple Syrup | upload | guitar | 1119 | 1430 | 795 | 55.6% | 71.0% | 62.4% |
| Maple Syrup | upload | bass | 180 | 167 | 125 | 74.9% | 69.4% | 72.0% |
| Earth Angel | mic | bass | 302 | 322 | 179 | 55.6% | 59.3% | 57.4% |
| My Girl | mic | guitar | 573 | 947 | 147 | 15.5% | 25.7% | 19.3% |
| My Girl | mic | bass | 289 | 125 | 48 | 38.4% | 16.6% | 23.2% |
| La Jolla | mic | guitar | 840 | 1131 | 525 | 46.4% | 62.5% | 53.3% |
| Bleed The Freak | upload | guitar | 1199 | 1765 | 296 | 16.8% | 24.7% | 20.0% |
| Bleed The Freak | upload | bass | 418 | 378 | 251 | 66.4% | 60.0% | 63.1% |
| What You Know | upload | guitar | 2065 | 1191 | 632 | 53.1% | 30.6% | 38.8% |
| What You Know | upload | bass | 523 | 429 | 255 | 59.4% | 48.8% | 53.6% |
| **Total, guitar, all songs** (6) |  |  | 6835 | 7700 | 2627 | 34.1% | 38.4% | **36.1%** |
| **Total, guitar, uploads** (3) |  |  | 4383 | 4386 | 1723 | 39.3% | 39.3% | **39.3%** |
| **Total, guitar, mic recordings** (3) |  |  | 2452 | 3314 | 904 | 27.3% | 36.9% | **31.4%** |
| **Total, bass, all songs** (7) |  |  | 2641 | 2178 | 1434 | 65.8% | 54.3% | **59.5%** |
| **Total, bass, uploads** (3) |  |  | 1121 | 974 | 631 | 64.8% | 56.3% | **60.2%** |
| **Total, bass, mic recordings** (4) |  |  | 1520 | 1204 | 803 | 66.7% | 52.8% | **59.0%** |

## String and fret

Of the matched notes only; a note that was not detected is already counted in note detection.

| Song | Input | Part | Matched notes | String | Fret | String and fret |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| Know Your Name | mic | guitar | 232 | 92.7% | 92.7% | 92.7% |
| Know Your Name | mic | bass | 32 | 100.0% | 100.0% | 100.0% |
| With Rob as My Witness | mic | bass | 544 | 33.8% | 33.8% | 33.8% |
| Maple Syrup | upload | guitar | 795 | 33.6% | 33.6% | 33.6% |
| Maple Syrup | upload | bass | 125 | 96.8% | 96.8% | 96.8% |
| Earth Angel | mic | bass | 179 | 72.6% | 72.6% | 72.6% |
| My Girl | mic | guitar | 147 | 51.0% | 51.0% | 51.0% |
| My Girl | mic | bass | 48 | 100.0% | 100.0% | 100.0% |
| La Jolla | mic | guitar | 525 | 85.9% | 35.2% | 35.2% |
| Bleed The Freak | upload | guitar | 296 | 69.6% | 0.0% | 0.0% |
| Bleed The Freak | upload | bass | 251 | 48.2% | 0.0% | 0.0% |
| What You Know | upload | guitar | 632 | 24.1% | 24.1% | 24.1% |
| What You Know | upload | bass | 255 | 73.3% | 73.3% | 73.3% |
| **Total, guitar, all songs** (6) |  |  | 2627 | 52.0% | 34.0% | **34.0%** |
| **Total, guitar, uploads** (3) |  |  | 1723 | 36.3% | 24.3% | **24.3%** |
| **Total, guitar, mic recordings** (3) |  |  | 904 | 82.0% | 52.5% | **52.5%** |
| **Total, bass, all songs** (7) |  |  | 1434 | 57.4% | 49.0% | **49.0%** |
| **Total, bass, uploads** (3) |  |  | 631 | 68.0% | 48.8% | **48.8%** |
| **Total, bass, mic recordings** (4) |  |  | 803 | 49.1% | 49.1% | **49.1%** |

## Playability

Playable is the share of all detected notes at most 4 frets from the notes that start up to 250 ms away, on a string that is free. Near position is the share of matched notes at most 4 frets from the reference, on any string. Fret offset is the most common fret difference among matched notes on the right string: anything but 0, for the song or for a string, points to a capo or another tuning.

| Song | Input | Part | Playable | Near position | Fret offset (notes) | Strings with an offset |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| Know Your Name | mic | guitar | 91.2% | 94.8% | 0 (215 of 215) | none |
| Know Your Name | mic | bass | 100.0% | 100.0% | 0 (32 of 32) | none |
| With Rob as My Witness | mic | bass | 96.8% | 33.8% | 0 (184 of 184) | none |
| Maple Syrup | upload | guitar | 83.7% | 50.1% | 0 (267 of 267) | none |
| Maple Syrup | upload | bass | 100.0% | 96.8% | 0 (121 of 121) | none |
| Earth Angel | mic | bass | 98.8% | 72.6% | 0 (130 of 130) | none |
| My Girl | mic | guitar | 87.8% | 66.0% | 0 (75 of 75) | none |
| My Girl | mic | bass | 99.2% | 100.0% | 0 (48 of 48) | none |
| La Jolla | mic | guitar | 96.7% | 96.4% | 0 (185 of 451, tied with -2) | string 6: +1, string 4: -2, string 2: +1 |
| Bleed The Freak | upload | guitar | 78.5% | 88.9% | -1 (206 of 206) | string 6: -1, string 5: -1, string 4: -1, string 3: -1, string 2: -1, string 1: -1 |
| Bleed The Freak | upload | bass | 80.4% | 81.3% | -1 (121 of 121) | string 4: -1, string 3: -1, string 2: -1, string 1: -1 |
| What You Know | upload | guitar | 72.1% | 35.3% | 0 (152 of 152) | none |
| What You Know | upload | bass | 97.9% | 73.3% | 0 (187 of 187) | none |
| **Total, guitar, all songs** (6) |  |  | **84.3%** | **65.0%** |  |  |
| **Total, guitar, uploads** (3) |  |  | **78.5%** | **51.3%** |  |  |
| **Total, guitar, mic recordings** (3) |  |  | **92.1%** | **91.0%** |  |  |
| **Total, bass, all songs** (7) |  |  | **95.0%** | **63.2%** |  |  |
| **Total, bass, uploads** (3) |  |  | **91.5%** | **81.1%** |  |  |
| **Total, bass, mic recordings** (4) |  |  | **97.9%** | **49.1%** |  |  |

## Chord accuracy

The share of the reference's beats whose chord matches. A beat with no reference chord is not counted.

| Song | Input | Beats counted | Correct | Chord accuracy |
| --- | --- | ---: | ---: | ---: |
| Know Your Name | mic | 234 | 143 | 61.1% |
| With Rob as My Witness | mic | 428 | 162 | 37.9% |
| Maple Syrup | upload | 453 | 361 | 79.7% |
| Earth Angel | mic | 300 | 152 | 50.7% |
| My Girl | mic | 289 | 184 | 63.7% |
| La Jolla | mic | 422 | 258 | 61.1% |
| Bleed The Freak | upload | 436 | 73 | 16.7% |
| What You Know | upload | 428 | 306 | 71.5% |
| **Total, all songs** (8) |  | 2990 | 1639 | **54.8%** |
| **Total, uploads** (3) |  | 1317 | 740 | **56.2%** |
| **Total, mic recordings** (5) |  | 1673 | 899 | **53.7%** |

## By tag

The same counts, pooled by the tags in `manifest.json`. Many groups hold one song, so read them as that song.

### Guitar

| Guitar | Part | Songs | Reference notes | Precision | Recall | F-measure | String and fret | Playable | Near position |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| acoustic | guitar | 1 | 840 | 46.4% | 62.5% | **53.3%** | 35.2% | 96.7% | 96.4% |
| electric | guitar | 5 | 5995 | 32.0% | 35.1% | **33.5%** | 33.7% | 82.2% | 57.1% |
| electric | bass | 5 | 1693 | 58.1% | 42.0% | **48.7%** | 54.6% | 93.1% | 83.3% |
| none | bass | 2 | 948 | 75.8% | 76.3% | **76.0%** | 43.4% | 97.5% | 43.4% |

### Tone

| Tone | Part | Songs | Reference notes | Precision | Recall | F-measure | String and fret | Playable | Near position |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| clean | guitar | 4 | 4517 | 34.1% | 34.0% | **34.1%** | 40.8% | 86.8% | 68.1% |
| clean | bass | 3 | 1095 | 49.3% | 30.6% | **37.8%** | 79.7% | 98.5% | 79.7% |
| crunch | guitar | 1 | 1119 | 55.6% | 71.0% | **62.4%** | 33.6% | 83.7% | 50.1% |
| crunch | bass | 1 | 180 | 74.9% | 69.4% | **72.0%** | 96.8% | 100.0% | 96.8% |
| distorted | guitar | 1 | 1199 | 16.8% | 24.7% | **20.0%** | 0.0% | 78.5% | 88.9% |
| distorted | bass | 1 | 418 | 66.4% | 60.0% | **63.1%** | 0.0% | 80.4% | 81.3% |
| not tagged | bass | 2 | 948 | 75.8% | 76.3% | **76.0%** | 43.4% | 97.5% | 43.4% |

### Mix

| Mix | Part | Songs | Reference notes | Precision | Recall | F-measure | String and fret | Playable | Near position |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| solo | guitar | 1 | 840 | 46.4% | 62.5% | **53.3%** | 35.2% | 96.7% | 96.4% |
| solo | bass | 2 | 948 | 75.8% | 76.3% | **76.0%** | 43.4% | 97.5% | 43.4% |
| band | guitar | 5 | 5995 | 32.0% | 35.1% | **33.5%** | 33.7% | 82.2% | 57.1% |
| band | bass | 5 | 1693 | 58.1% | 42.0% | **48.7%** | 54.6% | 93.1% | 83.3% |

### Input

| Input | Part | Songs | Reference notes | Precision | Recall | F-measure | String and fret | Playable | Near position |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| upload | guitar | 3 | 4383 | 39.3% | 39.3% | **39.3%** | 24.3% | 78.5% | 51.3% |
| upload | bass | 3 | 1121 | 64.8% | 56.3% | **60.2%** | 48.8% | 91.5% | 81.1% |
| mic | guitar | 3 | 2452 | 27.3% | 36.9% | **31.4%** | 52.5% | 92.1% | 91.0% |
| mic | bass | 4 | 1520 | 66.7% | 52.8% | **59.0%** | 49.1% | 97.9% | 49.1% |

### Tuning or held-out

| Tuning or held-out | Part | Songs | Reference notes | Precision | Recall | F-measure | String and fret | Playable | Near position |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| tuning | guitar | 2 | 2158 | 38.5% | 47.6% | **42.6%** | 46.9% | 87.2% | 60.2% |
| tuning | bass | 3 | 1109 | 75.9% | 63.2% | **69.0%** | 48.1% | 97.8% | 48.1% |
| held-out | guitar | 4 | 4677 | 31.8% | 34.2% | **33.0%** | 25.8% | 82.8% | 68.1% |
| held-out | bass | 4 | 1532 | 58.5% | 47.8% | **52.6%** | 49.8% | 93.0% | 77.6% |
