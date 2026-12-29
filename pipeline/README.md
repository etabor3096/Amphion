# pipeline/

The Python analysis code: the processing function that turns an uploaded song into tab data (SDD 5.1, DD-02, DD-16).
Demucs separates the guitar and bass parts, a note model trained for each instrument finds their notes (librosa's pYIN pitch
tracker is the fallback for the bass), the tab-assignment module picks strings and frets (DD-15), madmom finds beats, chords and key, and librosa finds
tempo and tuning.

Belongs here: the `amphion_pipeline` package, its tests, the RC-20 JSON Schema, pinned requirements, and the
Cloud Run function that wraps the package (`function/`, P4-01: upload trigger, ownership and type checks, guaranteed audio deletion;
P4-02: the analysis inside the job; see `function/README.md`) and its container (`Dockerfile`, built on Cloud Build by
`function/deploy.sh`).

Does not belong here: audio files, separated parts, or secrets (RC-03, RC-06, ARCHITECTURE.md rule A3). Audio is
never committed or stored. The test clip is generated in memory by `tests/conftest.py`.

## Set up (Python 3.10 only)

For the proposal's proof of concept the stack runs in a pinned virtualenv, not a container (Elijah's amendment on #46,
2026-11-09). Containerizing moves to P4-01.

```bash
cd pipeline
python3.10 -m venv .venv          # or: uv venv --python 3.10 .venv
source .venv/bin/activate
pip install -r requirements-build.txt                     # build tools first (madmom compiles from source)
pip install --no-build-isolation -r requirements.txt      # then the pinned stack
python -m pytest                                          # the smoke test: about 40 s the first time, 10 s after
```

The first Demucs run downloads its model (about 55 MB for `htdemucs_6s`), and the first note detection its two (about 100 MB each). The install needs about
8 minutes and 1.5 GB of disk, mostly PyTorch.

`tests/test_stack_smoke.py` imports each library and runs it on a generated 10-second clip: librosa (tempo, tuning),
madmom (downbeats, chords, key), Basic Pitch (notes) and Demucs (six-part separation, checking `guitar` and `bass` are
present). It checks that the stack works together, not that it is accurate. Accuracy is `benchmark/` (P1-03).

## Run it (P1-04)

```bash
cd pipeline && source .venv/bin/activate
python -m amphion_pipeline song.wav -o result.json     # add -v to print the time each stage takes
```

MP3, M4A and WAV are read. M4A (and any other compressed format libsndfile cannot read) is decoded by `ffmpeg`, which the container
has too. Without `ffmpeg` a Mac falls back to Core Audio, whose samples differ in the last bit from run to run: enough to change a few notes. Without `-o` the JSON is printed to stdout and anything the libraries
print goes to stderr, so `python -m amphion_pipeline song.wav 2>/dev/null | jq .` works. The exit code is 0 on success, 2 for a
missing file and 1 for any other failure; on failure no output file is written (RC-09). A 10-second clip takes about
10 s and a 3-minute song about 2 minutes (see the timings below).

| Stage (one module each) | Library | Output |
| --- | --- | --- |
| `audio.py` load | librosa, hashlib | 44.1 kHz stereo and mono mix; SHA-256 of the input file's exact bytes |
| `separate.py` | Demucs `htdemucs_6s` | guitar and bass parts, written only to a temp folder |
| `note_model.py`, `note_model_mlx.py` | PyTorch, and MLX on a Mac | guitar and bass notes: start, length, pitch, confidence (see below) |
| `bass_notes.py` | librosa pYIN | bass notes from the pitch track, used when the bass model finds too few (see below) |
| `beats.py` | madmom | beat and downbeat times, beats per bar |
| `harmony.py` | madmom | chord segments (from the song without drums and vocals), key |
| `tempo_tuning.py` | librosa | tempo (BPM), tuning offset (cents from A = 440 Hz) |
| `tab_assign.py` | project code | a string and fret for every note (P1-05); weights in `tab_weights.py` |
| `fast_kernels.py` | PyTorch, Numba, SciPy | faster versions of madmom's and librosa's slow loops, with the same results (see *Speed* below) |
| `run.py` | | runs the stages, builds and validates the document |

## The RC-20 format (fixed here, schema version 1)

`rc20.schema.json` is the format (ARCHITECTURE.md rule A8: changing it needs a `schemaVersion` bump and Elijah's
approval). Its field names mirror `demo/src/mock/types.ts`, but four values can be null where the demo type is a plain
number: a note's `string` and `fret`, a chord's `confidence`, and `beatsPerBar`. The viewer (POC-03) and the demo's
types have to accept null before a result loads unchanged. Decisions worth knowing:

- **Song time.** Every time is seconds from the start of the input file, rounded to the millisecond (RC-18).
- **`schemaVersion` and `audioSha256`** are top-level fields (approved by Elijah on 2026-11-09, see #49). The hash equals
  `shasum -a 256 song.wav`. A player compares it with its own copy of the audio (RC-19).
- **`string` and `fret`** come from the tab-assignment step (P1-05). String 1 is the highest-pitched string. Both are
  null or both are set, and they are null only for a note with no legal position (see below). No note is ever dropped.
- **Unknown is null (RC-11).** `key`, `bpm`, `tuningOffsetCents` and `beatsPerBar` are null when they could not be found,
  and a failure in one of the key, tempo or tuning stages gives null with a warning, never a guess.
- **A missing part is null.** `bass` (or `guitar`) is null when no notes were found in that part. The app then says
  "No bass part found" (US-08). The threshold is "no notes at all" for now; the benchmark may tune it.
- **Other failures stop the run.** If separation, note detection, beats or chords fail, nothing is written (RC-09).
- **`confidence` on a note** is how sure the note model is that a note starts there, or pYIN's average voicing probability
  when the bass came from the pitch tracker (0 to 1). **On a chord** it is the chord model's own average probability, over the chord's frames, of the
  chord it named (`chord_posteriors` in `harmony.py`: forward-backward on madmom's chord CRF, so the chord names and times
  do not change). The schema still allows null for a chord; results made before P6-01 have null there.
- **Low-confidence flags (P6-01, OQ-01).** `confidence.json` holds the two thresholds: `noteThreshold` (guitar and bass)
  and `chordThreshold`. A note or chord below its threshold that the user has not edited is marked "?" in the app, and
  the service counts them into the song's `flaggedCount` when it sets Ready (`function/results.py`). The flags are not
  stored per note: they follow from `confidence` and the threshold, so the RC-20 format is unchanged (A8). The app keeps
  the same values in `ios/Models/NoteEdits.swift` (`LowConfidence`); `tests/test_confidence_config.py` fails if they
  differ. How the values were chosen: `docs/decisions/OQ-01-confidence-thresholds.md`.
- **Tuning** is librosa's estimate and is only good to about 10 cents.
- **Chord names** are `E`, `C#m` and so on. madmom's chord model knows only major and minor, and "no chord" stretches
  are left out.
- **The temp folder.** Separated parts exist only in a folder created under the system temp folder (or `--tmp-dir`) and
  are deleted when the run ends: on success, on any exception, and on SIGTERM (tests cover each, RC-03, rule A3).

## Finding the notes: a model per instrument

`note_model.py` finds the notes with the high-resolution transcription network of Kong et al. (arXiv:2010.01815), using weights that
Riley et al. trained for guitar (`guitar-gaps.pth`, arXiv:2408.08653) and bass (`filobass_20000_iterations.pth`). They come from
https://huggingface.co/xavriley/midi-transcription-models (tagged MIT) at a pinned revision, and load without running any code from the
file. The network code is a small inference-only version of the authors', with their default thresholds. Before the change below it
gave exactly the same notes on the two guitar parts compared (La Jolla and What You Know). It replaced Basic Pitch on 2026-12-26: `benchmark/reports/2026-12-26-note-models-after.md` has the scores. `notes.py` (Basic Pitch) and
`onsets.py` are no longer part of a run. They stay for `benchmark/tools/separation_loss.py` and for comparison.

**The bass has a fallback.** On a phone recording of a full band the bass is faint and the model misses most of it. So the pitch tracker
below runs too, and `choose_bass_notes` uses its notes when the model finds fewer than 56% as many. That limit is the midpoint between
the tuning song where the model fails (22%) and the lowest where it works (90%). It is not perfect: on My Girl (62%) the model is
used although the pitch tracker scores higher.

**Speed.** The network reads 10-second pieces that overlap by half. `_activations` gives the same numbers, to within rounding, as working through them one at a time, in less time:

- Two pieces share each half, so its convolutions are computed once. The authors' code computes them twice. (The convolutions then see the real audio past a
  piece's edge, not zeros: 92% to 100% of each part's notes stayed within 10 ms, and the all-song totals moved by 0.1 points or less.)
- Each normalization is folded into the convolution before it, and the recurrent layers take 16 pieces at a time.
- The four networks run side by side on one core each. Guitar and bass run at the same time and would otherwise fight over the cores.
  An NVIDIA GPU does the whole model, one job at a time (not tested: no machine here has one).
- On a Mac the convolutions run on the GPU (`note_model_mlx.py`), because PyTorch has no fast one for a Mac's CPU. They use MLX and not PyTorch's `mps`, which can
  go on with wrong numbers after a GPU error. If MLX reports an error, the CPU takes over. `AMPHION_DEVICE=cpu` or `mps` keeps the note models on the CPU.

Before and after: `../benchmark/reports/2026-12-29-note-models-faster.md`.

## Tracking the bass's pitch (P1-06)

`bass_notes.py` tracks the pitch with librosa's pYIN and cuts the track into
notes, because Basic Pitch reported the wrong octave: on the benchmark's phone recordings the bass's fundamental is several
times weaker than its 2nd and 3rd harmonics (the 2nd is 6.7 times stronger on Know Your Name), and Basic Pitch returns the
harmonic, 12, 19 or 24 semitones too high. pYIN follows the period of the whole sound, so a weak fundamental does not
fool it. A bass plays one note at a time, which is what a single pitch track assumes. Every setting is a named value in
`BassParams`, chosen from the middle of a flat range on the benchmark (`benchmark/README.md`, "Tuning").

**A bass recorded alone skips separation for its notes.** The separator puts much of a phone-recorded bass into its
guitar part (34% of the energy on With Rob as My Witness), and the bass note finder never hears it. `is_bass_alone` in
`separate.py` spots such a recording when under 1.5% of its energy is above 400 Hz and under 2% is in the separated
drums, vocals, piano and "other" parts. The bass notes then come from the recording itself and `guitar` is null. Any
other recording is handled as before. The check has seen one real solo bass recording, so treat it as provisional
(`benchmark/README.md`, "A bass recorded alone"). A very dark, low guitar played with a bass or by itself could in
theory pass both tests and lose its guitar tab; none of the cuts tried did.

**Chords** are found on the song without its drums and vocals (the sum of the Demucs bass, guitar, piano and "other"
parts, kept in memory and never written), which is a cleaner input than the full mix.

**Note starts are the model's own.** Moving them onto madmom's detected plucks, as was done for Basic Pitch, helped one tuning song (Maple
Syrup guitar, 60.8% to 61.9%) and hurt another (Know Your Name guitar, 23.3% to 21.4%), so it was dropped.

## Choosing strings and frets (P1-05, DD-15)

`tab_assign.py` gives each note a string and fret. Every option for a pitch is scored, and a beam search keeps the best
partial tabs through the whole song (`beam_width` in `tab_weights.py`, 32 by default; the search for 460 notes takes
10 ms). Notes that start within 50 ms of each other form one column and are placed together.

- **Weights by instrument.** The guitar uses `DEFAULT_WEIGHTS` and the bass uses `BASS_WEIGHTS` (`WEIGHTS_BY_INSTRUMENT`).
  Published bass tabs stay in position on the low strings (the open string above is penalised, a thicker string is
  preferred, crossing strings costs a little), which the guitar's weights do not do.
- **Preferences** (all named, adjustable weights in `tab_weights.py`, with a comment each): open strings, then lower
  frets; notes in one column within 4 frets (open strings do not count); a small cost for moving the hand between
  columns, smaller when there is time to move. Tune them against the benchmark and report the scores (rule A9).
- **Hard rules:** no two notes that sound together share a string, whether they start together or one is still ringing
  from earlier (a note rings until its end time, forgiving 80 ms of detector error); frets run 0 to 20 (the demo's limit;
  the schema allows 24); the fret matches the tuning offset.
- **Tuning offset.** The pipeline's own estimate is a fraction of a semitone, so it never moves a position. A whole
  semitone offset cannot be measured (OQ-05), but the code supports one: `tuning_offset_cents=-100` makes the open low
  string one semitone flat, so pitch 39 is fret 0 on string 6 instead of unplayable.
- **A note with no legal position** keeps `string` and `fret` null and a warning is logged with the count. That happens
  for a pitch below the lowest string (for example a detector error one semitone below a bass's low E), above fret 20, or
  a seventh simultaneous note on a six-string guitar. It is never dropped and never given a wrong position.
- **Known limit.** The "still ringing" rule is strict. If the detector reports long overlapping notes, some notes that
  fit only one string will come out null instead of cutting the earlier note, as a player would. The benchmark (P1-03)
  will show whether that is worth relaxing.

## Processing time for a 3-minute song (P1-07, RC-08, RISK-02)

Measured 2026-11-16 with `python tools/time_stages.py song.wav --threads N`, each row in a fresh process (so each pays
for loading the models once, as a cold instance would). Seconds per stage:

| Threads | load | separate (Demucs) | notes (Basic Pitch) | beats (madmom) | chords (madmom) | key, tempo, tuning | tab | **Total** | Peak memory |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 2 | 0.3 | 76.4 | 7.5 | 12.3 | 38.6 | 4.3 | 0.0 | **140 s** | 2.2 GB |
| 4 | 0.5 | 68.3 | 5.5 | 12.6 | 38.4 | 4.1 | 0.0 | **129 s** | 2.8 GB |
| 4 (repeat) | 0.4 | 71.1 | 5.8 | 12.3 | 38.7 | 4.3 | 0.0 | **133 s** | 2.7 GB |
| 4 (repeat, after the determinism fix) | 0.3 | 70.1 | 5.7 | 12.6 | 39.2 | 4.5 | 0.0 | **133 s** | 2.4 GB |
| 8 | 0.4 | 61.4 | 8.2 | 13.3 | 39.4 | 4.3 | 0.0 | **127 s** | 2.4 GB |
| 10 (all cores) | 0.4 | 68.6 | 10.1 | 12.5 | 41.8 | 4.5 | 0.0 | **138 s** | 2.8 GB |

**What was measured, and what was not.** The audio is the generated 10-second clip repeated 18 times (a 180.0 s file), not
a real song: the separation, beat and chord stages take time that depends on the length of the file, not on what is in it,
but the note and tab stages scale with how many notes there are. The machine is an Apple M5 (4 performance and 6
efficiency cores, 16 GB), not a container: there is no Docker here, and containerizing moved to P4-01. This Mac cannot pin
cores, so `--threads` limits the thread pools of PyTorch, the note models, NumPy, numba and ONNX Runtime instead of giving the process
exactly N CPUs. Upload, Cloud Run cold start, model download and the Firestore writes are not included. Treat the numbers
as a lower bound for a cloud CPU, which is likely slower per core than an M5.

**Findings.**

- **More threads barely help.** 2 threads took 140 s and 8 took 127 s. Demucs is the biggest stage (61 to 76 s) and scales
  weakly. The chord (39 s) and beat (13 s) stages (madmom) and the key, tempo and tuning stage (4 s) stages do not speed up with more threads (chords stayed at 38 to 42 s).
  Together they are about 56 s of every run. So an 8 vCPU instance should not be paid for as things stand; 2 to 4
  vCPU gives nearly the same time.
- **Memory.** Peak use was 2.2 to 2.8 GB, so size the instance comfortably above that.
- **Repeatable.** The 4-thread run took 129, 133 and 133 s, within 3%. While timing I also found that the pipeline was not
  repeatable: Demucs adds a random time offset by default, so the parts and the notes changed from run to run. That is
  fixed (`shifts=0` in `separate.py`) and `tests/test_run.py` now checks that two runs give the same result.

**Does RC-08 look reachable on CPU? Not as the pipeline stands.** RC-08 wants a 3-minute song at Ready in under 2 minutes
from upload. The analysis alone took 127 to 140 s on a fast laptop CPU, which already misses it before upload and cold
start are added, and a cloud vCPU will probably be slower. This is one synthetic file on one machine, so it is an early
signal, not a verdict. Options, none of them taken here (OD-06 says CPU until P1-07 and P4-06 measure it, and a GPU needs
a cost check and Elijah's approval):

1. **Run the stages that do not need each other at the same time.** Done and measured, see *Overlapping the stages*
   below: only about 9% faster on this Mac, not the 70 to 85 s estimated here.
2. A GPU for Demucs (cost check and approval first).
3. Relax RC-08 (Elijah's decision).

P4-06 repeats this on the deployed service, which is the measurement that counts: 4 to 6 minutes from upload to Ready at
8 vCPU (`../docs/decisions/RC-08-cloud-processing-time.md`).

### A 4:05 song (measured 2026-12-01, #128)

The limit is now 4:05 (RC-07). Real song cut to 179.9 s and 245.0 s, default overlapped stages, Apple M5, a fresh process
per run:

| Length | Run | total | Peak memory |
|---|---|---:|---:|
| 3:00 | 1, 2 | 150.6 s, 137.2 s | 2.9 GB, 4.1 GB |
| 4:05 | 1, 2 | 190.2 s, 197.6 s | 3.9 GB, 3.5 GB |

Time grows about in line with length (1.35 times for 1.36 times the audio); memory did not clearly grow, so keep an
instance above 4 GB. This is a laptop CPU with two runs per length, not a deployed service. Full table, and the open
question of RC-08 for a 4:05 song, in `docs/decisions/RC-07-song-limit-4-05.md`.

### Overlapping the stages (measured 2026-11-22)

`analyze()` now runs the stages that do not need each other at the same time, in threads: beats and key, tempo and tuning
(they only need the mixed audio) run while Demucs separates, then guitar notes, bass notes and chords (they need the separated
parts) run side by side. In the timings, `notes` is the guitar, `bass` the bass model and `pitch` the bass's pitch tracker; before 2026-12-29 `bass` was both of those, and before 2026-12-26 `notes` was guitar and bass. `--sequential` on the command line, or `analyze(..., parallel=False)`, runs one stage at a time. `-v` now also
prints `total`, the real time; with overlap the stage times add up to more than it.

Measured on the Apple M5 (4 performance, 6 efficiency cores, 16 GB) with Maple Syrup, a real 3-minute song, runs
alternating sequential and parallel so machine drift affects both:

| | Run 1 | Run 2 | Mean |
|---|---:|---:|---:|
| One stage at a time (`--sequential`) | 115.8 s | 116.9 s | **116.3 s** |
| Overlapped (default) | 110.0 s | 101.8 s | **105.9 s** |

On a 60 s excerpt, three alternating pairs averaged 39.5 s against 37.3 s (about 5% faster). Peak memory on that excerpt went from
2.44 GB to 2.85 GB, so size an instance about 0.4 GB higher than the sequential figures above.

- **The result is identical.** The output file was byte-for-byte the same as the sequential run, and the same as the
  PR #112 baseline output, on all three benchmark songs, so no benchmark score can change (A9). `tests/test_run.py` checks
  that overlapped and one-at-a-time runs give equal documents, that a failure in a stage that runs beside Demucs still
  leaves no tab and no separated parts on disk (RC-03, RC-09), and that `total` is reported.
- **The gain is small, most likely because the cores are already busy.** Demucs uses its threads and the other libraries
  start their own pools, so overlapped stages can slow each other down. Separation time also varied a lot between runs on
  this Mac (about 39 s to 71 s, and the 71 s run had nothing else of the pipeline beside it), so compare only alternating
  runs, not single ones. The picture above (about 106 s, RC-08 wants under 120 s including upload and cold start) is
  better but not enough on its own. A first, non-alternating run looked 25% slower (131 s against 106 s); that was machine
  noise, which is why the table alternates.
- **What would move it further** is more or faster cores for Demucs, which is the GPU option (item 2) and a cost decision
  for Elijah, or a cloud CPU with more performance cores than this laptop has. P4-06 is where that gets measured.

### Speed: compiled loops and a GPU for Demucs (measured 2026-12-26)

Every table above is from before this change. Full before and after numbers: `../benchmark/reports/2026-12-26-speed.md`.

- **madmom had been running without its fast convolution.** It uses OpenCV if that is installed and otherwise falls back, without
  a warning, to SciPy on one core. We had never installed OpenCV. `fast_kernels.py` does that convolution with PyTorch, so no library
  was added. It also compiles madmom's recurrent layers, batches its spectrogram and shortens librosa's pYIN search.
- **OpenCV was tried too, and PyTorch is faster.** One 3:11 song, 4 alternating runs, median: chords 12.1 s with OpenCV 5.1.0 and 1.1 s with PyTorch,
  key 3.6 s and 0.4 s, with the same chords and key. So OpenCV is not in `requirements.txt`, and having it installed changes nothing.
- **These patch library internals**, so `tests/test_fast_kernels.py` compares each with the original. Run it after changing a pin.
- **Demucs uses a GPU when there is one** (`pick_device` in `separate.py`): NVIDIA, then Apple, then the CPU. Set
  `AMPHION_DEVICE=cpu` to get what Cloud Run does today. The Apple GPU's parts differ from the CPU's at about -85 dB, enough to add
  or drop a couple of borderline guitar notes in a song, so compare benchmark runs made on the same device.
- **On a Mac, `demucs-mlx` runs the same Demucs model** 1.7 to 2 times as fast as PyTorch's `mps` (`../benchmark/reports/2026-12-28-demucs-mlx.md`).
  `requirements.txt` installs it only there, and its parts differ more from PyTorch's (about -55 to -59 dB on the guitar and bass, in a 30 s excerpt). It downloads the weights
  converted by its author (`huggingface.co/ssmall256/demucs-mlx`) and checks their SHA-256. Set `AMPHION_DEVICE=mps` for
  PyTorch on the GPU. If the GPU runs out of memory or times out (seen once, with two test suites running beside it), separation starts over on the CPU.
- **Tried on the Mac and not kept:** more than 4 CPU threads, several segments per batch (both slower) and half precision (slower,
  and the parts came out wrong).

## What had to be pinned or built from source, and why (RISK-04)

All four libraries install and run together on Python 3.10, but not out of the box. Verified 2026-11-16 on macOS 27 /
Apple silicon: a new `python -m venv` (Python 3.10.21) with plain `pip`, running exactly the two install commands above,
installed with no errors in about 8 minutes. Then `pip check` reported no broken requirements and `python -m pytest`
passed 4 tests in 37 s (the first run, including the Demucs model download). The `.venv` used for development was built
with `uv` from the same pins.

| Item | Problem | What we do |
| --- | --- | --- |
| **madmom** | The last PyPI release (0.16.1, 2018) fails twice on Python 3.10: it does not declare Cython as a build dependency, and it imports `collections.MutableSequence`, which Python 3.10 removed. | Install upstream `main` at a pinned commit (`27f032e`, "0.17.dev0") from git. Its pretrained models are included. It builds with `--no-build-isolation`, so Cython, setuptools, wheel and numpy go in `requirements-build.txt` first. |
| **numpy** | madmom's C extensions are compiled against the numpy that is installed when it builds. | Pin `numpy==2.2.6` in both requirements files. Change both together and rebuild madmom. |
| **setuptools** | madmom and resampy (a librosa dependency) import `pkg_resources`, which setuptools 81 and later removed. | Pin `setuptools==80.10.2`. |
| **scipy** | `scipy` 1.15.x ships a native module (`_propack`) that fails to load on this macOS (`section '__DATA/__thread_bss' has a zero-fill section type`), and that breaks `import madmom`. 1.14.1 and 1.13.1 load fine. 1.15 is also the last release that supports Python 3.10. | Pin `scipy==1.14.1`. Retest on the Linux container in P4-01; the pin may be relaxable there. |
| **Basic Pitch backend** | With nothing chosen, Basic Pitch uses CoreML on macOS and TensorFlow or TFLite elsewhere, so notes could differ between a laptop and the container. | Install `onnxruntime` and always pass the ONNX model path (`build_icassp_2022_model_path(FilenameSuffix.onnx)`). TensorFlow is not installed. |
| **torch** | Demucs needs it. coremltools (pulled in on macOS by Basic Pitch) warns that it has only been tested up to torch 2.7. The warning is harmless because the CoreML path is not used. | Pin `torch==2.14.1`. |

No library had to be replaced to make the stack install. Basic Pitch was replaced later, for accuracy (above; approved by Elijah on 2026-12-26, A10).

## Not done here

- The container image (P4-01) and the processing timings (P1-07).
- Linux: the `python-tests` check installs these pins on GitHub's `ubuntu-latest` runner (x86-64, with the CPU build of
  torch) and runs the tests. Its first run passed on 2026-11-30 (93 pipeline tests, 58 benchmark tests). That is not the
  P4 container, and accuracy scores have not been compared between Linux and macOS.
