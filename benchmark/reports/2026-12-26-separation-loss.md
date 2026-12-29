# Guitar notes with and without separation, 2026-12-26

- Versions: demucs 4.1.0, basic-pitch 0.4.0, onnxruntime 1.23.2, torch 2.14.1, librosa 0.11.0
- The guitar note stage is the pipeline's own; only its input changes

- Run on the Apple GPU with the compiled loops (#224); its scores equal the CPU pipeline's within 0.1 point

```bash
python benchmark/tools/separation_loss.py --audio-dir benchmark/audio/trimmed --out benchmark/reports/2026-12-26-separation-loss.md
```

**What separation costs.** On the one recording of a guitar alone (La Jolla), separating loses 4 points: 53.3% against 57.3% on the recording itself.
For the other five songs together it is worth keeping: 30.5% separated, 29.0% without drums and vocals, 25.2% on the full mix. It helps the two cleaner
uploads most (Maple Syrup, What You Know) and hurts Bleed The Freak (7.4% against 14.4%), where the distorted guitar is probably spread over several
parts. On the three mic recordings together, separation scores lowest: 31.4%, against 34.6% without drums and vocals and 33.2% on the full mix. No single
input wins every song, and even a solo guitar stays under 60%, which suggests **the note finder is a larger limit than the separation.** That rests on one
solo recording, whose reference is not checked by ear yet.

Six songs, four of them held out, so this says where the loss is; it does not choose a setting (RC-10).

Each cell is precision / recall / **F-measure**.

| Song | separated | no drums or vocals | full mix |
| --- | ---: | ---: | ---: |
| Know Your Name (mic) | 18.8% / 22.3% / **20.4%** | 22.3% / 24.3% / **23.2%** | 23.0% / 20.6% / **21.7%** |
| Maple Syrup (upload) | 55.5% / 71.0% / **62.3%** | 53.2% / 62.6% / **57.6%** | 45.2% / 53.5% / **49.0%** |
| My Girl (mic) | 15.5% / 25.7% / **19.3%** | 15.5% / 24.3% / **19.0%** | 14.5% / 20.6% / **17.1%** |
| La Jolla (mic, guitar alone) | 46.4% / 62.5% / **53.3%** | 52.3% / 68.3% / **59.3%** | 52.5% / 63.2% / **57.3%** |
| Bleed The Freak (upload) | 6.2% / 9.1% / **7.4%** | 10.0% / 15.7% / **12.2%** | 12.5% / 16.8% / **14.4%** |
| What You Know (upload) | 53.1% / 30.6% / **38.8%** | 40.7% / 26.3% / **32.0%** | 28.6% / 18.3% / **22.3%** |
| **All: all songs** | 31.7% / 35.7% / **33.6%** | 31.3% / 35.1% / **33.1%** | 29.1% / 29.9% / **29.5%** |
| **All: mic recordings** | 27.3% / 36.9% / **31.4%** | 30.9% / 39.4% / **34.6%** | 31.4% / 35.2% / **33.2%** |
| **All: songs with other instruments** | 29.1% / 31.9% / **30.5%** | 27.8% / 30.4% / **29.0%** | 25.2% / 25.2% / **25.2%** |
| **All: uploads** | 35.0% / 35.0% / **35.0%** | 31.6% / 32.7% / **32.1%** | 27.7% / 26.9% / **27.3%** |
