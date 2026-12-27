# Note models: run time, before and after, 2026-12-26

**Before** is `dev` at `d4954be` (Basic Pitch and pYIN). **After** adds the guitar and bass note models (`note_model.py`), which run on the CPU
on a Mac. Apple M5, 16 GB, plugged in, a new process per run, so each run also loads the models. Process start-up is not in the totals.

## One song, repeated

My Girl (2:46), 3 rounds, alternating the four columns. Seconds: median (lowest to highest). Stages overlap, so they add up to more than the total.

| Stage | Before, Apple GPU | After, Apple GPU | Before, CPU only | After, CPU only |
| --- | ---: | ---: | ---: | ---: |
| Separate (Demucs) | 15.6 (14.5 to 15.7) | 15.4 (14.8 to 16.0) | 59.2 (54.9 to 60.8) | 44.8 (44.5 to 46.5) |
| Guitar notes | 4.1 (4.0 to 4.8) | 22.0 (19.8 to 23.4) | 4.9 (4.8 to 4.9) | 18.2 (17.8 to 19.0) |
| Bass notes | 4.7 (4.6 to 5.5) | 27.8 (24.7 to 28.6) | 6.5 (5.5 to 6.5) | 22.1 (21.6 to 22.8) |
| **Total, real time** | **20.6 (19.4 to 21.6)** | **43.6 (39.9 to 45.1)** | **66.0 (60.7 to 67.6)** | **66.9 (66.7 to 69.6)** |

**With the Apple GPU a run takes 2.1 times as long. On the CPU alone the total hardly changes, but do not read that as free:** finding notes takes about
16 s longer, and separation happened to be about 14 s faster in every "after" run. The separation code is the same and the cause was not found.

## Every benchmark song

One run each, after, Apple GPU: 37.7 to 76.1 s a song, 425.2 s for all 8 (192.8 s in `2026-12-26-speed.md`, on another occasion).

## Memory

Bleed The Freak (4:03), one run, after, CPU only: 142 s and a peak of 7.2 GB. The 2.9 to 4.1 GB in `pipeline/function/deploy.sh` is from older
code. It fits the deployed 16 GiB, but going back to 8 GiB is no longer safe to assume. The code before this change was not measured the same way.

## Not measured

Cloud Run (8 vCPU, no GPU, 540 s limit). Its last measured worst case, on older and slower code, was 353 s (`docs/decisions/RC-08-cloud-processing-time.md`).
