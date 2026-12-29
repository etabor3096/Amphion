# Demucs through MLX on a Mac, before and after, 2026-12-26

**Out of date:** measured before the guitar and bass note models (#238). See `2026-12-28-demucs-mlx.md`. The compiled Basic Pitch note search described
here was removed, because no run uses Basic Pitch now.

**Before** is #224 (`21760c6`: compiled loops, Demucs on the Apple GPU with PyTorch). **After** adds `demucs-mlx` 1.6.1, which runs the same
`htdemucs_6s` weights with Apple's MLX library, and the compiled Basic Pitch note search. Apple M5, 16 GB, plugged in. A new process per run, so
each run also loads the models. Library imports are not in the totals.

## Speed

3 rounds of all 8 songs, alternating before and after. Seconds: median (lowest to highest).

| Song | Before | After | |
| --- | ---: | ---: | ---: |
| bleed-the-freak | 28.4 (24.9 to 28.5) | 19.1 (19.0 to 19.3) | 1.5x |
| earth-angel | 19.9 (18.1 to 20.0) | 12.9 (12.8 to 13.1) | 1.5x |
| know-your-name | 23.8 (20.9 to 24.0) | 17.9 (17.5 to 18.2) | 1.3x |
| la-jolla | 25.3 (25.2 to 25.5) | 18.2 (17.9 to 18.4) | 1.4x |
| maple-syrup | 23.3 (22.8 to 23.4) | 16.1 (16.0 to 16.6) | 1.4x |
| my-girl | 21.2 (21.2 to 22.1) | 15.4 (15.3 to 15.8) | 1.4x |
| what-you-know | 23.7 (23.0 to 27.4) | 16.6 (16.5 to 26.8) | 1.4x |
| with-rob-as-my-witness | 22.0 (21.9 to 22.3) | 14.7 (14.3 to 15.5) | 1.5x |
| **All 8, per round** | **187.3 (180.3 to 191.1)** | **131.6 (130.8 to 141.3)** | **1.4x** |

The Demucs stage went from 17.2 s to 9.2 s (median of the 24 runs, model loading included). **The bass stage got slower,** 6.0 s to 7.6 s, and the guitar stage did
not get faster, 5.5 s in both (the 18 runs with a guitar). By itself, on one song, guitar note finding went from 3.4 s to 1.7 s (3 alternating runs), with the same
notes. Why that does not show in the whole pipeline was not measured. The raw output of that test was not kept.

Against `dev` before #224 (1260.0 s, one run), 131.6 s is **9.6 times faster**.

## Accuracy (A9)

| Measure, all songs | Before | After |
| --- | ---: | ---: |
| Guitar note F-measure | 33.6% | 33.6% |
| Bass note F-measure | 52.3% | 52.1% |
| Guitar string and fret | 36.6% | 36.6% |
| Bass string and fret | 55.7% | 55.7% |
| Chord accuracy | 54.8% | 54.8% |

- **Matched notes:** 3 fewer guitar notes of 2,440 and 4 fewer bass notes of 1,260. One more beat has the right chord.
- **More notes differ than in #224.** On a 30 s excerpt the separated guitar and bass differ from PyTorch's by about 55 and 59 dB, against about 85 dB between PyTorch's
  CPU and GPU. Between these before and after runs, of 10,153 notes: 323 start at the same time with another length (59 of them by more than 50 ms), 108
  start at another time, and 101 are in one run only. Notes are paired by pitch and nearest start within 150 ms.
- **Chords:** 5 of 8 songs have some chord with another name, start or end: 11 of 97 in With Rob as My Witness, 10 of 103 in Earth Angel, 1 or 2 in La Jolla, Maple Syrup
  and My Girl.
- The compiled note search returns exactly Basic Pitch's own notes. Tests compare the two.

## What this does not show

- **Cloud Run gets the note search only.** MLX runs on a Mac, and `requirements.txt` installs `demucs-mlx` only there.
- **The note search on a CPU alone was not timed.** Numba compiles it once in each new process.
- One laptop. All three rounds gave identical results on all 8 songs.
- Running out of GPU memory goes back to PyTorch on the CPU, tested with a simulated error only.

## Where the model comes from

`demucs-mlx` (MIT) downloads its copy of the model the first time, from `huggingface.co/ssmall256/demucs-mlx`: the `htdemucs_6s` weights converted to Apple's format by the
library's author, not by Meta. The library checks the file's SHA-256.
