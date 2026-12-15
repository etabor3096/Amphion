# RC-07: the song length limit is 4:05

**Decided by Elijah on 2026-12-01 (Issue #128, Proposal Update #3).** Songs may be up to **4:05 (245 s)**, up from 3:00.
This changes RC-07, the Pass/Fail Checks of US-04 and US-05, SDD 2.2 and OQ-04. `docs/SDD.txt` carries an amendment note;
`docs/SDD.pdf` has not been regenerated and still says 3 minutes (Elijah's to update).

## What changed

| Where | Change |
| --- | --- |
| iPhone app | `SongLength.limit` is 245 s; messages and the Add Song text say 4:05 |
| React demo | Import check, record auto-stop and timer (`/ 4:05`), and the microphone text |
| Benchmark | The manifest schema caps `duration` at 245 s |
| Docs | `POLICY.md`, `ROADMAP.md` (OQ-04), `README.md`, the SDD amendment |
| Not built yet | The microphone auto-stop (#59) and the backend length re-check (#63) must use 4:05; both have a comment saying so |

The MP3 allowance in `SongLength.encoderPadding` rose from 0.15 s to 0.2 s. A 4:05 MP3 with no length header and an 8 kHz
sample rate reads 245.16 s with ffmpeg and LAME, which the old allowance would have rejected. At 3:00 the same file read 180.144 s.

## Processing time and memory at 4:05 (OQ-04 asked for this before the change)

Real pipeline (`python -m amphion_pipeline song.wav -v`, default overlapped stages, `pipeline/` pins) on an Apple M5
(16 GB), one real song cut to 179.9 s and to 245.0 s. Each run was in a fresh process. Seconds:

| Length | Run | beats | separate | notes | chords | **total** | Peak memory |
|---|---|---:|---:|---:|---:|---:|---:|
| 3:00 | 1 | 25.6 | 82.5 | 34.4 | 67.6 | **150.6** | 2.9 GB |
| 3:00 | 2 | 25.4 | 73.6 | 32.2 | 63.2 | **137.2** | 4.1 GB |
| 4:05 | 1 | 34.9 | 104.0 | 43.6 | 85.7 | **190.2** | 3.9 GB |
| 4:05 | 2 | 34.3 | 108.3 | 45.8 | 88.8 | **197.6** | 3.5 GB |

- **Time grows in line with length.** The mean total went from 144 s to 194 s, 1.35 times longer for 1.36 times the audio.
  Cost per song is also about 1.35 times higher on a CPU service billed by the second. I did not price it in dollars.
- **Memory did not clearly grow.** Peak use was 2.9 to 4.1 GB at 3:00 and 3.5 to 3.9 GB at 4:05, so size a cloud instance
  above 4 GB. Two runs per length is too few to say more.
- **Not measured:** a container or cloud CPU, upload, cold start and the Firestore writes. Treat the times as a lower bound.
- The stage times in the table overlap in time, so they add up to more than the total.

## Open: RC-08 for a 4:05 song (Elijah's decision)

RC-08 still says a **3-minute** song must reach Ready in under 2 minutes. This change does not touch it. The measurement shows:

- A 3:00 song already took 137 to 151 s on this Mac, over RC-08 before upload and cold start (see `pipeline/README.md`).
- A 4:05 song took 190 to 198 s, about 3 minutes 15 seconds, so a 4:05 song has no processing-time target and would miss
  any target set for 3:00.

Choices, none taken here (OD-06): relax RC-08, for example by scaling it with the length of the song; run the stages in
parallel on a larger instance; or use a GPU after a cost check. Until Elijah decides, nothing in the app promises a time.
