# The tuning given by the user, before and after, 2026-12-26

**Measured with the old note finders (Basic Pitch and pYIN).** With the note models: `2026-12-28-given-tuning.md`.

**Before:** the pipeline assumes standard tuning. **After:** La Jolla and Bleed The Freak are run with the tuning in `benchmark/manifest.json`, which is what their
published tabs say and what a user would pick. Same code, machine (Apple M5, GPU) and settings, end to end from the audio.

```bash
python -m amphion_pipeline la-jolla.m4a --guitar-tuning "F2 A2 C3 G3 C4 E4" -o results/la-jolla.json
python -m amphion_pipeline bleed-the-freak.mp3 --guitar-tuning "D#2 G#2 C#3 F#3 A#3 D#4" --bass-tuning "D#1 G#1 C#2 F#2" -o results/bleed-the-freak.json
```

String / fret / both, of the matched notes:

| Song | Part | Before | After |
| --- | --- | ---: | ---: |
| La Jolla | guitar | 85.9% / 35.2% / **35.2%** | 79.8% / 79.8% / **79.8%** |
| Bleed The Freak | guitar | 79.8% / 0.0% / **0.0%** | 71.6% / 71.6% / **71.6%** |
| Bleed The Freak | bass | 45.5% / 0.0% / **0.0%** | 72.7% / 72.7% / **72.7%** |
| **All 6 songs with a guitar** | guitar | 51.1% / 36.6% / **36.6%** | 49.4% / 49.4% / **49.4%** |
| **All 7 songs with a bass** | bass | 58.5% / 55.7% / **55.7%** | 60.2% / 60.2% / **60.2%** |

| All songs | Before | After |
| --- | ---: | ---: |
| Playable, guitar / bass | 84.3% / 95.0% | 85.8% / 98.3% |
| Near position, guitar / bass | 63.2% / 60.2% | 63.1% / 60.2% |
| Note F-measure, guitar / bass | 33.6% / 52.3% | 33.6% / 52.3% |

- **Got worse:** the string alone on both guitars (85.9% to 79.8%, and 79.8% to 71.6%). Before, the string was often right with a wrong fret, so the note on the page
  was still wrong. Bleed The Freak's guitar also lost near positions (90.8% to 85.3%).
- **Notes with no position** in Bleed The Freak fell from 52 to 29 on the guitar and from 72 to 0 on the bass.
- The other 6 songs are in standard tuning, so their results are the ones without a tuning, not a second run.
- **With no tuning given, all 8 result files are byte for byte the same** as without this change.
- The two songs are held out (RC-10). Nothing was tuned on them: their tuning is an input, like the audio.
- La Jolla's two runs also differ a little in what was detected on the guitar: 12 notes have another start or length, or are in one run only, and some confidences moved.
  Five bass confidences moved too (by at most 0.003), and the tuning is not used at that stage, so it did not cause this. The likely cause is the GPU, with another
  job running at the time; that was not proven. Repeated twice without a tuning, La Jolla and Bleed The Freak matched the first run exactly.
