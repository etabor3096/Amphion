# RC-08 on the deployed service: upload to Ready takes 4 to 6 minutes, not under 2

**Measured on 2026-12-11 for Issue #68 (P4-06).** RC-08 ("a 3-minute song must finish processing in under 2 minutes from
upload to Ready", under normal network conditions) is **not met** on
the deployed CPU service. Relaxing RC-08 or moving to a GPU is Elijah's decision (#68 guardrail). One sizing change was
made, because the original size would make long songs fail: the service now runs on **8 vCPU and 16 GiB** (was 4 and 8).

## How it was measured

- The real service, `amphion-process-upload` on Cloud Run in `us-central1`, project `amphion-e368e`. The image is from
  PR #163, with one song at a time per instance and a 540 s timeout.
- Each run:
  - created a Processing song record under a test uid (`e2e-claude-test`);
  - copied the benchmark file to `uploads/{uid}/{songId}`;
  - polled the record every 3 s until its status was no longer `processing`.
- "Upload to Ready" runs from the end of the copy to the first poll that saw `ready`. So it is up to 3 s late, and it
  includes Eventarc delivery and any cold start.
- Songs ran one after another, 20 s apart.
- Every song ended `ready` with its tab chunks, and the logs show one run per upload.
- The test records were deleted afterward.

## Results at 4 vCPU and 8 GiB (the size deployed with #64)

| Song | Length | Upload to Ready |
| --- | ---: | ---: |
| My Girl (mic) | 2:46 | 475.9 s |
| Earth Angel (mic, bass alone) | 2:50 | 426.3 s |
| What You Know (upload) | 3:11 | 516.8 s |
| With Rob as My Witness (mic, bass alone) | 3:16 | 471.5 s |
| La Jolla (mic) | 3:30 | 506.0 s |
| **Median / worst** | | **475.9 s / 516.8 s** |
| My Girl again (the Issue's re-run check) | 2:46 | 423.2 s (11% faster than its first run) |

The stages run side by side and all compete for the 4 vCPUs. From the service logs for these runs, in seconds:

| Stage | Range |
| --- | ---: |
| separate (Demucs) | 228 to 282 |
| beats | 176 to 211 |
| chords | 163 to 205 |
| details | 129 to 159 |
| notes | 75 to 128 |

That is about three times slower than the same pipeline on an Apple M5 (`RC-07-song-limit-4-05.md`: 137 to 151 s for 3:00).

**Why 4 vCPU had to change:** the slowest rate was 2.87 s per second of audio (My Girl's first run, 475.9 s for 165.7 s).
At that rate a 4:05 song (the limit, RC-07) would take about 700 s, which is past the 540 s timeout. The run would be killed and the watchdog would fail the song.

## Results at 8 vCPU and 16 GiB (deployed now)

| Song | Length | Upload to Ready | Same song at 4 vCPU |
| --- | ---: | ---: | ---: |
| My Girl | 2:46 | 309.0 s | 475.9 / 423.2 s |
| La Jolla | 3:30 | 352.7 s | 506.0 s |
| What You Know | 3:11 | 261.0 s | 516.8 s |
| Maple Syrup (upload) | 4:04 | 318.6 s | not run |
| Bleed The Freak (upload) | 4:03 | 345.5 s | not run |
| **Median / worst** | | **318.6 s / 352.7 s** | |

The two songs at the 4:05 limit took 319 s and 346 s, so the longest songs fit the 540 s timeout with about 190 s to spare.
The slowest rate here is 1.86 s per second of audio (My Girl); at that rate a 4:05 song would take about 460 s, still inside
the timeout. One run per song.

## Cost per song (estimate)

Cloud Run with request-based billing, Tier 1 list prices assumed: \$0.000024 per vCPU-second and \$0.0000025 per GiB-second.
These are not checked against today's price page, and the estimate ignores the free tier, Eventarc, Storage, Firestore and
Cloud Build.

| Size | Median time | CPU | Memory | **Per song** | 1,000 songs |
| --- | ---: | ---: | ---: | ---: | ---: |
| 4 vCPU, 8 GiB | 476 s | \$0.046 | \$0.010 | **≈ \$0.055** | ≈ \$55 |
| 8 vCPU, 16 GiB | 319 s | \$0.061 | \$0.013 | **≈ \$0.074** | ≈ \$74 |

8 vCPU costs about 35% more per song and is about a third faster. Memory could likely go back to 8 GiB (peak measured 4.1 GB),
saving about \$0.006 per song; 16 GiB is what was tested.

## For Elijah (RC-08, RISK-02, OD-06)

RC-08 is missed by a wide margin on CPU: over 5 minutes at the median, not 2. The options, none taken here:

1. **Relax RC-08**, for example to "within 6 minutes for a 4:05 song". The app already shows Processing and works while a
   song waits.
2. **GPU (OD-06).** Demucs, the largest stage, is built for GPUs. Cloud Run offers NVIDIA L4 GPUs in some regions, but
   that changes cost and region.
3. **Pipeline work:** fewer overlapping stages fighting for CPU, a lighter separation model, or reusing Demucs' output for
   beats and chords. This changes accuracy (A9: benchmark again).

## Re-run

`pipeline/function/deploy.sh` now defaults to `CPU=8` and `MEMORY=16Gi`. The timing script used is in the PR description.
