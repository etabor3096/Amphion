# Demucs through MLX on a Mac, before and after, 2026-12-26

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

The Demucs stage went from 17.2 s to 9.2 s (median of the 24 runs, model loading included). Guitar and bass notes did not get faster in these
runs (5.0 to 5.3 s and 6.0 to 7.6 s): they now overlap more with other work. By itself, on one song, guitar note finding went from 3.4 s to 1.7 s
(3 alternating runs), with the same notes.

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
- **More notes differ than in #224.** The separated parts match PyTorch's at about 50 to 59 dB, against about 85 dB between PyTorch's CPU and GPU.
  Against the CPU, about 3% of notes changed length (305), 99 starts moved and 105 notes are in one run only.
- The compiled note search returns exactly Basic Pitch's own notes. Tests compare the two.

## What this does not show

- **Cloud Run gets the note search only.** MLX runs on a Mac, and `requirements.txt` installs `demucs-mlx` only there.
- One laptop. The repeatability of the output was compared on one song (3 identical results).
- A smaller difference was not found: 32-bit attention in MLX was no closer to PyTorch than its default.
- Also tried: Demucs as ONNX (`demucs-onnx`) on the CPU, 2.4 to 5.8 s per segment against PyTorch's 2.0 to 2.4 s, so not used.
