# Demucs through MLX on a Mac, with the note models, 2026-12-28

`2026-12-26-demucs-mlx.md` was measured before the guitar and bass note models (#238). This repeats it with them.
**Before** is `dev` at `073fe2d` (Demucs on the Apple GPU with PyTorch). **After** is `258684c`, the same pipeline with `demucs-mlx` 1.6.1. Apple M5, 16 GB,
plugged in. A new process per run, so each run also loads the models. Library imports are not in the totals.

## Speed

Before and after alternate. Seconds: median (lowest to highest) of 3 runs for three songs.

| Song | Before | After | |
| --- | ---: | ---: | ---: |
| know-your-name | 64.3 (60.3 to 73.8) | 47.0 (45.3 to 54.9) | 1.4x |
| my-girl | 61.2 (46.9 to 64.9) | 47.2 (38.8 to 51.6) | 1.3x |
| what-you-know | 62.0 (54.0 to 72.9) | 52.1 (44.0 to 58.2) | 1.2x |
| **All 8 songs, one run** | **441.6** | **377.3** | **1.2x** |

By stage, over all 14 runs of each side (the guitar stage: the 12 with a guitar). Stages overlap, so they add up to more than the total.

| Stage | Before | After |
| --- | ---: | ---: |
| Separate (Demucs) | 26.6 (16.3 to 37.6) | 13.7 (7.9 to 19.5) |
| Guitar notes | 28.7 (24.6 to 38.0) | 29.7 (24.7 to 38.1) |
| Bass notes | 32.9 (19.8 to 45.3) | 34.4 (19.8 to 45.0) |
| Beats | 3.4 (3.1 to 4.1) | 4.1 (3.4 to 6.1) |
| Tempo and tuning (details) | 1.7 (1.6 to 2.3) | 2.0 (1.6 to 3.2) |
| Chords and key | 0.7 (0.4 to 1.3) | 0.8 (0.5 to 1.1) |
| Strings and frets | 0.1 (0.0 to 0.4) | 0.2 (0.0 to 0.4) |
| Load | 0.2 (0.2 to 0.2) | 0.2 (0.2 to 0.3) |

- **Every other stage except loading was a little slower,** from 1.5 s on the bass (32.9 to 34.4 s) down to about 0.1 s. The cause was not measured.
- **Demucs is 1.7 to 2 times as fast** (1.7 in the full round of 8 songs, 187.9 to 113.3 s; 1.9 by the medians above), **but a song gains less than before,** because finding the notes is now the longest part and runs on the CPU either way.
- **The times vary a lot.** The same song's Demucs stage took from 16.3 to 31.4 s before and from 7.9 to 17.0 s after (My Girl). The cause was not
  found. In the single full round, Maple Syrup (47.5 to 48.6 s) and My Girl (46.9 to 47.2 s) were not faster.

## Accuracy (A9)

All 8 songs. The 3 runs of each of the three repeated songs gave identical results on each side.

| Measure, all songs | Before | After |
| --- | ---: | ---: |
| Guitar note F-measure | 44.6% | 44.5% |
| Bass note F-measure | 68.1% | 68.1% |
| Guitar string and fret | 40.6% | 40.7% |
| Bass string and fret | 48.4% | 48.4% |
| Chord accuracy | 54.8% | 54.8% |

- Matched notes: 3,260 guitar notes on both sides; 1,619 bass notes before and 1,620 after.
- Of about 10,195 notes, 1,504 start at the same time with another length (94 of them by more than 50 ms), 43 start at another time, and 62 are in one
  run only. Notes are paired by pitch and nearest start within 150 ms.
- 5 of 8 songs have some chord with another name, start or end: 11 of 97 in With Rob as My Witness, about 10 of 103 in Earth Angel, 1 or 2 in La Jolla, Maple
  Syrup and My Girl.

## What this does not show

- **Cloud Run is unchanged.** MLX runs on a Mac only, and `requirements.txt` installs it only there.
- One laptop. Five of the songs were run once on each side.
- Running out of GPU memory goes back to PyTorch on the CPU, tested with a simulated error only.
