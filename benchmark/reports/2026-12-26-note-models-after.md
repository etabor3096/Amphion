# Benchmark report 2026-12-26

- Results: a local run of all 8 songs with the guitar and bass note models (`note_model.py`), Demucs on the Apple GPU, not committed
- Compare with `2026-12-26-bleed-reference-after.md`: same references, Basic Pitch and pYIN instead of the models. Speed: `2026-12-26-note-models-speed.md`
- La Jolla, Maple Syrup and With Rob as My Witness were rerun after note ends were limited to the length of the song; no other song had a note past its end
- Songs scored: 8 (the full RC-10 set is 10)
- Note match: pitch equal and onset within 50 ms (mir_eval 0.8.2); note ends are not scored
- Totals pool the counts of every song in the group; they are not an average of the per-song percentages

## Note detection

| Song | Input | Part | Reference notes | Detected | Matched | Precision | Recall | F-measure |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | mic | guitar | 1039 | 995 | 239 | 24.0% | 23.0% | 23.5% |
| Know Your Name | mic | bass | 283 | 125 | 32 | 25.6% | 11.3% | 15.7% |
| With Rob as My Witness | mic | bass | 646 | 567 | 510 | 89.9% | 78.9% | 84.1% |
| Maple Syrup | upload | guitar | 1119 | 1493 | 792 | 53.0% | 70.8% | 60.6% |
| Maple Syrup | upload | bass | 180 | 172 | 150 | 87.2% | 83.3% | 85.2% |
| Earth Angel | mic | bass | 302 | 317 | 219 | 69.1% | 72.5% | 70.8% |
| My Girl | mic | guitar | 573 | 1117 | 174 | 15.6% | 30.4% | 20.6% |
| My Girl | mic | bass | 289 | 78 | 28 | 35.9% | 9.7% | 15.3% |
| La Jolla | mic | guitar | 840 | 886 | 565 | 63.8% | 67.3% | 65.5% |
| Bleed The Freak | upload | guitar | 1199 | 1072 | 442 | 41.2% | 36.9% | 38.9% |
| Bleed The Freak | upload | bass | 418 | 362 | 278 | 76.8% | 66.5% | 71.3% |
| What You Know | upload | guitar | 2065 | 2234 | 1048 | 46.9% | 50.8% | 48.8% |
| What You Know | upload | bass | 523 | 496 | 402 | 81.0% | 76.9% | 78.9% |
| **Total, guitar, all songs** (6) |  |  | 6835 | 7797 | 3260 | 41.8% | 47.7% | **44.6%** |
| **Total, guitar, uploads** (3) |  |  | 4383 | 4799 | 2282 | 47.6% | 52.1% | **49.7%** |
| **Total, guitar, mic recordings** (3) |  |  | 2452 | 2998 | 978 | 32.6% | 39.9% | **35.9%** |
| **Total, bass, all songs** (7) |  |  | 2641 | 2117 | 1619 | 76.5% | 61.3% | **68.1%** |
| **Total, bass, uploads** (3) |  |  | 1121 | 1030 | 830 | 80.6% | 74.0% | **77.2%** |
| **Total, bass, mic recordings** (4) |  |  | 1520 | 1087 | 789 | 72.6% | 51.9% | **60.5%** |

## String and fret

Of the matched notes only; a note that was not detected is already counted in note detection.

| Song | Input | Part | Matched notes | String | Fret | String and fret |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| Know Your Name | mic | guitar | 239 | 91.2% | 91.2% | 91.2% |
| Know Your Name | mic | bass | 32 | 100.0% | 100.0% | 100.0% |
| With Rob as My Witness | mic | bass | 510 | 25.9% | 25.9% | 25.9% |
| Maple Syrup | upload | guitar | 792 | 62.6% | 62.6% | 62.6% |
| Maple Syrup | upload | bass | 150 | 91.3% | 91.3% | 91.3% |
| Earth Angel | mic | bass | 219 | 64.8% | 64.8% | 64.8% |
| My Girl | mic | guitar | 174 | 41.4% | 41.4% | 41.4% |
| My Girl | mic | bass | 28 | 100.0% | 100.0% | 100.0% |
| La Jolla | mic | guitar | 565 | 81.4% | 32.7% | 32.7% |
| Bleed The Freak | upload | guitar | 442 | 74.0% | 0.0% | 0.0% |
| Bleed The Freak | upload | bass | 278 | 66.2% | 0.0% | 0.0% |
| What You Know | upload | guitar | 1048 | 33.5% | 33.5% | 33.5% |
| What You Know | upload | bass | 402 | 77.6% | 77.6% | 77.6% |
| **Total, guitar, all songs** (6) |  |  | 3260 | 59.0% | 40.6% | **40.6%** |
| **Total, guitar, uploads** (3) |  |  | 2282 | 51.4% | 37.1% | **37.1%** |
| **Total, guitar, mic recordings** (3) |  |  | 978 | 76.7% | 48.6% | **48.6%** |
| **Total, bass, all songs** (7) |  |  | 1619 | 59.7% | 48.4% | **48.4%** |
| **Total, bass, uploads** (3) |  |  | 830 | 76.3% | 54.1% | **54.1%** |
| **Total, bass, mic recordings** (4) |  |  | 789 | 42.3% | 42.3% | **42.3%** |

## Playability

Playable is the share of all detected notes at most 4 frets from the notes that start up to 250 ms away, on a string that is free. Near position is the share of matched notes at most 4 frets from the reference, on any string. Fret offset is the most common fret difference among matched notes on the right string: anything but 0, for the song or for a string, points to a capo or another tuning.

| Song | Input | Part | Playable | Near position | Fret offset (notes) | Strings with an offset |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| Know Your Name | mic | guitar | 93.4% | 91.2% | 0 (218 of 218) | none |
| Know Your Name | mic | bass | 100.0% | 100.0% | 0 (32 of 32) | none |
| With Rob as My Witness | mic | bass | 96.6% | 25.9% | 0 (132 of 132) | none |
| Maple Syrup | upload | guitar | 81.6% | 73.1% | 0 (496 of 496) | none |
| Maple Syrup | upload | bass | 97.7% | 91.3% | 0 (137 of 137) | none |
| Earth Angel | mic | bass | 99.1% | 64.8% | 0 (142 of 142) | none |
| My Girl | mic | guitar | 89.2% | 57.5% | 0 (72 of 72) | none |
| My Girl | mic | bass | 100.0% | 100.0% | 0 (28 of 28) | none |
| La Jolla | mic | guitar | 98.4% | 98.4% | 0 (185 of 460) | string 6: +1, string 4: -2, string 2: +1 |
| Bleed The Freak | upload | guitar | 85.2% | 89.6% | -1 (327 of 327) | string 6: -1, string 5: -1, string 4: -1, string 3: -1, string 1: -1 |
| Bleed The Freak | upload | bass | 94.8% | 90.3% | -1 (184 of 184) | string 4: -1, string 3: -1, string 2: -1, string 1: -1 |
| What You Know | upload | guitar | 58.1% | 43.2% | 0 (351 of 351) | none |
| What You Know | upload | bass | 99.2% | 77.6% | 0 (312 of 312) | none |
| **Total, guitar, all songs** (6) |  |  | **79.9%** | **70.6%** |  |  |
| **Total, guitar, uploads** (3) |  |  | **71.5%** | **62.6%** |  |  |
| **Total, guitar, mic recordings** (3) |  |  | **93.3%** | **89.4%** |  |  |
| **Total, bass, all songs** (7) |  |  | **97.7%** | **63.9%** |  |  |
| **Total, bass, uploads** (3) |  |  | **97.4%** | **84.3%** |  |  |
| **Total, bass, mic recordings** (4) |  |  | **98.0%** | **42.3%** |  |  |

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
| acoustic | guitar | 1 | 840 | 63.8% | 67.3% | **65.5%** | 32.7% | 98.4% | 98.4% |
| electric | guitar | 5 | 5995 | 39.0% | 45.0% | **41.8%** | 42.2% | 77.5% | 64.8% |
| electric | bass | 5 | 1693 | 72.2% | 52.6% | **60.8%** | 57.2% | 97.8% | 85.4% |
| none | bass | 2 | 948 | 82.5% | 76.9% | **79.6%** | 37.6% | 97.5% | 37.6% |

### Tone

| Tone | Part | Songs | Reference notes | Precision | Recall | F-measure | String and fret | Playable | Near position |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| clean | guitar | 4 | 4517 | 38.7% | 44.9% | **41.6%** | 40.8% | 78.3% | 65.5% |
| clean | bass | 3 | 1095 | 66.1% | 42.2% | **51.5%** | 80.5% | 99.4% | 80.5% |
| crunch | guitar | 1 | 1119 | 53.0% | 70.8% | **60.6%** | 62.6% | 81.6% | 73.1% |
| crunch | bass | 1 | 180 | 87.2% | 83.3% | **85.2%** | 91.3% | 97.7% | 91.3% |
| distorted | guitar | 1 | 1199 | 41.2% | 36.9% | **38.9%** | 0.0% | 85.2% | 89.6% |
| distorted | bass | 1 | 418 | 76.8% | 66.5% | **71.3%** | 0.0% | 94.8% | 90.3% |
| not tagged | bass | 2 | 948 | 82.5% | 76.9% | **79.6%** | 37.6% | 97.5% | 37.6% |

### Mix

| Mix | Part | Songs | Reference notes | Precision | Recall | F-measure | String and fret | Playable | Near position |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| solo | guitar | 1 | 840 | 63.8% | 67.3% | **65.5%** | 32.7% | 98.4% | 98.4% |
| solo | bass | 2 | 948 | 82.5% | 76.9% | **79.6%** | 37.6% | 97.5% | 37.6% |
| band | guitar | 5 | 5995 | 39.0% | 45.0% | **41.8%** | 42.2% | 77.5% | 64.8% |
| band | bass | 5 | 1693 | 72.2% | 52.6% | **60.8%** | 57.2% | 97.8% | 85.4% |

### Input

| Input | Part | Songs | Reference notes | Precision | Recall | F-measure | String and fret | Playable | Near position |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| upload | guitar | 3 | 4383 | 47.6% | 52.1% | **49.7%** | 37.1% | 71.5% | 62.6% |
| upload | bass | 3 | 1121 | 80.6% | 74.0% | **77.2%** | 54.1% | 97.4% | 84.3% |
| mic | guitar | 3 | 2452 | 32.6% | 39.9% | **35.9%** | 48.6% | 93.3% | 89.4% |
| mic | bass | 4 | 1520 | 72.6% | 51.9% | **60.5%** | 42.3% | 98.0% | 42.3% |

### Tuning or held-out

| Tuning or held-out | Part | Songs | Reference notes | Precision | Recall | F-measure | String and fret | Playable | Near position |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| tuning | guitar | 2 | 2158 | 41.4% | 47.8% | **44.4%** | 69.3% | 86.3% | 77.3% |
| tuning | bass | 3 | 1109 | 80.1% | 62.4% | **70.1%** | 43.5% | 97.3% | 43.5% |
| held-out | guitar | 4 | 4677 | 42.0% | 47.7% | **44.6%** | 27.3% | 76.8% | 67.5% |
| held-out | bass | 4 | 1532 | 74.0% | 60.5% | **66.6%** | 52.0% | 97.9% | 79.1% |
