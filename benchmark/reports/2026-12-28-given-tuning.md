# The tuning given by the user, with the note models, 2026-12-28

**Before** is `dev` with the guitar and bass note models, always assuming standard tuning (`2026-12-26-note-models-after.md`). **After** gives La Jolla and
Bleed The Freak the tuning in `benchmark/manifest.json`, which is what their published tabs say. Same machine (Apple M5, Demucs on the GPU), end to end.

```bash
python -m amphion_pipeline la-jolla.m4a --guitar-tuning "F2 A2 C3 G3 C4 E4" -o results/la-jolla.json
python -m amphion_pipeline bleed-the-freak.mp3 --guitar-tuning "D#2 G#2 C#3 F#3 A#3 D#4" --bass-tuning "D#1 G#1 C#2 F#2" -o results/bleed-the-freak.json
```

String / fret / both, of the matched notes:

| Song | Part | Before | After |
| --- | --- | ---: | ---: |
| La Jolla | guitar | 81.4% / 32.7% / **32.7%** | 85.1% / 85.1% / **85.1%** |
| Bleed The Freak | guitar | 74.0% / 0.0% / **0.0%** | 69.5% / 69.5% / **69.5%** |
| Bleed The Freak | bass | 66.2% / 0.0% / **0.0%** | 74.4% / 74.4% / **74.4%** |
| **All 6 songs with a guitar** | guitar | 59.0% / 40.6% / **40.6%** | 59.1% / 59.1% / **59.1%** |
| **All 7 songs with a bass** | bass | 59.7% / 48.4% / **48.4%** | 61.2% / 61.2% / **61.2%** |

| All songs | Before | After |
| --- | ---: | ---: |
| Notes with the right pitch, start, string and fret, of all reference notes, guitar / bass | 19.4% / 29.7% | **28.3% / 37.6%** |
| Note F-measure, guitar / bass | 44.6% / 68.1% | 44.7% / 68.1% |
| Playable, guitar / bass | 79.9% / 97.7% | 80.6% / 98.1% |
| Near position, guitar / bass | 70.6% / 63.9% | 69.8% / 61.2% |

- **Got worse:** Bleed The Freak's string alone on the guitar (74.0% to 69.5%) and its near position (guitar 89.6% to 81.2%, bass 90.3% to 74.4%).
- **Notes with no playable position** in Bleed The Freak rose from 25 to 36 on the guitar and fell from 19 to 8 on the bass. La Jolla's 3 are gone.
- The note models listen down to the lowest string given, so Bleed The Freak gains a few notes on its lowest strings (matched: guitar 442 to 452, bass 278 to 281).
- The other 6 songs are in standard tuning, so their results are the ones from the "before" run, not a second run.
- The two songs are held out (RC-10). Nothing was tuned on them: their tuning is an input, like the audio.
- One run per song.
