# Faster guitar and bass note models, 2026-12-29

**Before** is `dev` at `4461859`. **After** is `f0a83c9`: the note models' recurrent layers take 16 pieces at a time, their normalizations are folded into the
convolutions, on a Mac the convolutions run on the GPU through MLX, and the bass's pitch tracker runs beside the bass model and not after it. Apple M5, 16 GB,
plugged in, nothing else running. A new process per run, so each run also loads the models. Library imports are not in the totals.

## Where the time went

One 5-second step of the guitar model on the Mac's CPU, before: convolutions 50%, recurrent layers 42%, everything else 8%. On a Mac, PyTorch
uses its slow general convolution on the CPU (`_ConvBackend.Slow2d`), and one recurrent piece at a time took about 3 times the CPU time per piece of 16 at once.

## Speed on a Mac

3 rounds of all 8 songs, alternating before and after. Seconds: median (lowest to highest).

| Song | Before | After | |
| --- | ---: | ---: | ---: |
| bleed-the-freak | 53.7 (53.5 to 53.9) | 19.8 (19.8 to 20.0) | 2.7x |
| earth-angel | 28.2 (27.7 to 28.3) | 14.0 (13.9 to 15.2) | 2.0x |
| know-your-name | 43.7 (42.0 to 44.2) | 19.0 (19.0 to 19.1) | 2.3x |
| la-jolla | 46.3 (46.0 to 46.6) | 18.9 (18.8 to 19.9) | 2.5x |
| maple-syrup | 41.2 (40.5 to 41.5) | 17.4 (17.0 to 17.5) | 2.4x |
| my-girl | 38.4 (38.3 to 38.5) | 16.4 (16.3 to 16.4) | 2.3x |
| what-you-know | 44.1 (43.6 to 44.8) | 18.2 (18.0 to 19.2) | 2.4x |
| with-rob-as-my-witness | 30.3 (30.1 to 30.7) | 16.4 (16.1 to 16.5) | 1.9x |
| **All 8, per round** | **325.1 (324.0 to 327.0)** | **140.0 (139.5 to 143.2)** | **2.3x** |

By stage, over all 24 runs of each side (guitar: the 18 with a guitar). Stages overlap, so they add up to more than the total.

| Stage | Before | After |
| --- | ---: | ---: |
| Load | 0.2 (0.2 to 0.3) | 0.2 (0.2 to 0.3) |
| Separate (Demucs) | 8.5 (7.6 to 10.0) | 8.9 (7.9 to 10.4) |
| Beats | 3.6 (3.2 to 5.8) | 4.0 (3.6 to 4.8) |
| Tempo and tuning (details) | 1.8 (1.6 to 3.2) | 2.1 (1.6 to 2.5) |
| Guitar notes | 28.9 (24.4 to 36.9) | 6.2 (4.3 to 10.3) |
| Bass notes | 33.1 (19.7 to 44.3), with the pitch tracker | 6.9 (4.3 to 10.6) |
| Bass pitch tracker | in the row above | 6.3 (5.3 to 8.2) |
| Chords | 0.6 (0.5 to 0.9) | 0.6 (0.5 to 0.8) |
| Strings and frets | 0.1 (0.0 to 0.4) | 0.2 (0.0 to 0.6) |

Separation, beats and details were a little slower, although this change does not touch them. The cause was not measured.

## Speed without a GPU

Cloud Run has no GPU and runs Linux, where PyTorch does have a fast convolution. Measured on a GitHub runner (Intel Xeon 6973P-C, 4 cores) with 2 minutes of
made-up plucks, 3 alternating rounds, models already loaded. "After" uses one worker per core, which is what the final code does with 4 cores.

| Finding the notes, Linux | Before | After | |
| --- | ---: | ---: | ---: |
| Guitar alone | 20.8 s (19.5 to 21.4) | 11.9 s (11.4 to 12.1) | 1.7x |
| Guitar, bass and pitch tracker together | 38.1 s (36.2 to 39.4) | 23.3 s (22.1 to 23.4) | 1.6x |
| Peak memory | 2.0 GB (2.0 to 2.1) | 2.3 GB (2.2 to 2.3) | more |

All 298 guitar notes were the same. With 8 workers on those 4 cores the time was about the same (24.0 s) and the memory 3.1 GB.

A second, slower machine (AMD EPYC 7763) showed what is left: about three quarters of the guitar model's work is the convolutions, and larger pieces, more pieces at once,
another memory layout and 16-bit numbers were all slower.

On the Mac with `AMPHION_DEVICE=cpu`, 3 alternating rounds:

| | Before | After | |
| --- | ---: | ---: | ---: |
| my-girl | 96.9 (85.6 to 97.2) | 79.9 (72.6 to 88.7) | 1.2x |
| what-you-know | 101.7 (91.3 to 109.7) | 89.3 (82.7 to 103.4) | 1.1x |
| Separate, both songs | 65.4 (59.3 to 72.5) | 62.9 (55.5 to 73.5) | |
| Guitar notes, both songs | 25.4 (21.2 to 30.9) | 20.6 (16.4 to 29.0) | 1.2x |
| Bass notes and pitch tracker, both songs | 31.2 (25.9 to 36.5) | 20.6 (16.6 to 28.7) and 13.5 (12.4 to 16.8), side by side | 1.5x |

## Memory

Bleed The Freak (4:03, near the 4:05 limit). Most a run had in RAM at once.

| | Before | After |
| --- | ---: | ---: |
| CPU only, 2 runs | 7.7 and 7.7 GB | 8.6 and 8.9 GB |
| With the Mac's GPU, 1 run | 6.3 GB | 9.7 GB |

It fits Cloud Run's 16 GiB. It would not fit 8 GiB.

## Accuracy (A9)

All 8 songs. Every score in the report is the same before and after. All three rounds gave identical files on each side.

| Measure, all songs | Before | After |
| --- | ---: | ---: |
| Guitar note F-measure | 44.5% | 44.5% |
| Bass note F-measure | 68.1% | 68.1% |
| Guitar string and fret | 40.8% | 40.8% |
| Bass string and fret | 48.4% | 48.4% |
| Chord accuracy | 54.8% | 54.8% |

Of 10,207 notes, none was added or lost. Two lengths changed by 10 ms, one note's start and length by 1 ms, and 19 confidences by 0.001.

## What this does not show

- **Cloud Run itself was not measured.** The Linux numbers are for the note stages alone, on another machine, with made-up audio. Demucs is still the longest
  part of a run on a CPU, and this does not change it.
- One laptop. The bass notes were compared on the Mac only.
- With an NVIDIA GPU the code runs as before (everything on it), which no machine here could test.
- After `f0a83c9`, the number of workers became the number of cores, at most 8. That changes nothing on this Mac, which has 10.
- Know Your Name has 994 guitar notes here and 1,002 in `2026-12-28-demucs-mlx.md`. That comes from how a Mac decodes M4A files (#244), not from this change.
