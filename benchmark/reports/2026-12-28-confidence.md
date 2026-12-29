# Confidence flags with the note models, 2026-12-28

`benchmark/calibrate_confidence.py` on the final results behind `2026-12-26-note-models-after.md` (not committed), at the thresholds in
`pipeline/confidence.json` (note 0.55, chord 0.75). The choice: `docs/decisions/OQ-01-confidence-thresholds.md`. The note threshold was picked by
Elijah, not by the rule, and the held-out songs below were not used to choose it.

## Confidence flags, tuning songs

Songs: Know Your Name, With Rob as My Witness, Maple Syrup.

### Notes, guitar and bass together: note threshold 0.55

3352 items, 1629 wrong (48.6%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0.40 | 429 | 12.8% | 72.3% | 19.0% | 73.4% | 71.7% |
| 0.45 | 615 | 18.3% | 72.4% | 27.3% | 74.8% | 71.0% |
| 0.50 | 796 | 23.7% | 70.5% | 34.4% | 73.4% | 68.9% |
| **0.55** | **1025** | **30.6%** | **67.1%** | **42.2%** | **68.6%** | **66.3%** |
| 0.60 | 1270 | 37.9% | 65.7% | 51.3% | 64.8% | 66.3% |
| 0.65 | 1553 | 46.3% | 63.4% | 60.5% | 61.2% | 64.8% |
| 0.70 | 1899 | 56.7% | 60.5% | 70.5% | 57.6% | 62.6% |

Per song at 0.55:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | mic | 1120 | 849 | 537 | 77.1% | 48.8% |
| With Rob as My Witness | mic | 567 | 57 | 119 | 17.6% | 36.8% |
| Maple Syrup | upload | 1665 | 723 | 369 | 68.6% | 35.0% |

Also counting a matched note on another string or fret as wrong: 2337 wrong, precision 75.2%, recall 33.0%.

### Guitar notes: note threshold 0.55

2488 items, 1457 wrong (58.6%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0.40 | 322 | 12.9% | 78.0% | 17.2% | 74.3% | 80.8% |
| 0.45 | 474 | 19.1% | 79.1% | 25.7% | 75.5% | 82.1% |
| 0.50 | 617 | 24.8% | 78.3% | 33.2% | 75.0% | 80.9% |
| **0.55** | **792** | **31.8%** | **75.6%** | **41.1%** | **71.3%** | **79.0%** |
| 0.60 | 979 | 39.3% | 74.3% | 49.9% | 67.3% | 80.2% |
| 0.65 | 1200 | 48.2% | 72.0% | 59.3% | 64.0% | 79.2% |
| 0.70 | 1471 | 59.1% | 69.5% | 70.1% | 60.2% | 78.6% |

Per song at 0.55:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | mic | 995 | 756 | 443 | 79.0% | 46.3% |
| Maple Syrup | upload | 1493 | 701 | 349 | 71.3% | 35.5% |

Also counting a matched note on another string or fret as wrong: 1774 wrong, precision 81.4%, recall 36.4%.

### Bass notes: note threshold 0.55

864 items, 172 wrong (19.9%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0.40 | 107 | 12.4% | 55.1% | 34.3% | 33.3% | 55.8% |
| 0.45 | 141 | 16.3% | 49.6% | 40.7% | 50.0% | 49.6% |
| 0.50 | 179 | 20.7% | 43.6% | 45.3% | 30.0% | 44.4% |
| **0.55** | **233** | **27.0%** | **38.2%** | **51.7%** | **20.0%** | **39.9%** |
| 0.60 | 291 | 33.7% | 37.1% | 62.8% | 22.2% | 38.6% |
| 0.65 | 353 | 40.9% | 34.3% | 70.3% | 20.5% | 36.0% |
| 0.70 | 428 | 49.5% | 29.7% | 73.8% | 19.6% | 31.0% |

Per song at 0.55:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Know Your Name | mic | 125 | 93 | 94 | 68.1% | 68.8% |
| With Rob as My Witness | mic | 567 | 57 | 119 | 17.6% | 36.8% |
| Maple Syrup | upload | 172 | 22 | 20 | 20.0% | 18.2% |

Also counting a matched note on another string or fret as wrong: 563 wrong, precision 54.1%, recall 22.4%.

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

- notes, guitar and bass together: 0.65
- guitar notes alone: 0.7
- bass notes alone: 0.3
- chords: 0.75

## Confidence flags, held-out songs, scored once at the configured thresholds

Songs: Earth Angel, My Girl, La Jolla, Bleed The Freak, What You Know.

### Notes, guitar and bass together: note threshold 0.55

6562 items, 3406 wrong (51.9%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **0.55** | **1884** | **28.7%** | **71.5%** | **39.6%** | **65.0%** | **84.0%** |

Per song at 0.55:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Earth Angel | mic | 317 | 98 | 17 | 76.5% | 13.3% |
| My Girl | mic | 1195 | 993 | 513 | 86.2% | 44.5% |
| La Jolla | mic | 886 | 321 | 119 | 75.6% | 28.0% |
| Bleed The Freak | upload | 1434 | 714 | 445 | 60.9% | 38.0% |
| What You Know | upload | 2730 | 1280 | 790 | 67.3% | 41.6% |

Also counting a matched note on another string or fret as wrong: 5472 wrong, precision 92.3%, recall 31.8%.

### Guitar notes: note threshold 0.55

5309 items, 3080 wrong (58.0%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **0.55** | **1665** | **31.4%** | **75.8%** | **41.0%** | **70.5%** | **85.2%** |

Per song at 0.55:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| My Girl | mic | 1117 | 943 | 483 | 87.6% | 44.9% |
| La Jolla | mic | 886 | 321 | 119 | 75.6% | 28.0% |
| Bleed The Freak | upload | 1072 | 630 | 329 | 70.2% | 36.7% |
| What You Know | upload | 2234 | 1186 | 734 | 70.6% | 43.7% |

Also counting a matched note on another string or fret as wrong: 4701 wrong, precision 94.5%, recall 33.5%.

### Bass notes: note threshold 0.55

1253 items, 326 wrong (26.0%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **0.55** | **219** | **17.5%** | **39.3%** | **26.4%** | **31.4%** | **68.1%** |

Per song at 0.55:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Earth Angel | mic | 317 | 98 | 17 | 76.5% | 13.3% |
| My Girl | mic | 78 | 50 | 30 | 63.3% | 38.0% |
| Bleed The Freak | upload | 362 | 84 | 116 | 34.5% | 47.6% |
| What You Know | upload | 496 | 94 | 56 | 25.0% | 14.9% |

Also counting a matched note on another string or fret as wrong: 771 wrong, precision 75.8%, recall 21.5%.

### Chords (beats with a chord shown): chord threshold 0.75

1834 items, 861 wrong (46.9%): flagging at random would be right that often.

| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **0.75** | **270** | **14.7%** | **63.7%** | **20.0%** | **88.2%** | **46.9%** |

Per song at 0.75:

| Song | Input | Items | Wrong | Flagged | Precision | Recall |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Earth Angel | mic | 283 | 131 | 125 | 43.2% | 41.2% |
| My Girl | mic | 278 | 94 | 23 | 65.2% | 16.0% |
| La Jolla | mic | 420 | 162 | 12 | 50.0% | 3.7% |
| Bleed The Freak | upload | 426 | 353 | 85 | 89.4% | 21.5% |
| What You Know | upload | 427 | 121 | 25 | 84.0% | 17.4% |
