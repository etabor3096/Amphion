# Public guitar datasets: what their licenses allow

**Status: OPEN.** The facts and the recommendation were written by the dev agent (Issue #217). Which datasets may be used is Elijah's decision. This is
not legal advice.

All sources were checked on 2026-12-29. Only the license pages, descriptions and papers were read; no dataset was downloaded. "Not stated" means not stated there.

## Summary

- **Clear to use in a product, by their license:** GuitarSet (acoustic, string and fret) and Guitar-TECHS (electric, notes per string). Both are CC BY 4.0, which asks
  for credit.
- **Not for a product:** GAPS recordings, SynthTab, IDMT-SMT-Guitar, GOAT, and DadaGP without a written agreement.
- **Needs a decision before the next deploy:** the guitar note model already in the pipeline was trained on GAPS. See below.

## The datasets

"Product" means training a model that a commercial app uses.

| Dataset | What it is | String and fret | Size | License | Product? |
| --- | --- | --- | --- | --- | --- |
| [GuitarSet](https://zenodo.org/records/3371780) 1.1.0 | Acoustic, about 3 hours, recorded per string | Yes | 8.2 GB | CC BY 4.0 | **Yes**, with credit |
| [Guitar-TECHS](https://zenodo.org/records/14963133) | Electric, 5.2 hours, 3 players, several microphones: techniques, chords, scales, excerpts | Notes per string, so the fret follows from the tuning | 4.1 GB | CC BY 4.0 | **Yes**, with credit |
| [EGSet12](https://zenodo.org/records/11406378) | Electric, 12 solo pieces, 6 minutes | Made to test tab transcription | 0.1 GB | CC BY 4.0 | **Yes**, but only big enough for testing |
| [EGDB-PG](https://zenodo.org/records/19789500) | Electric: the 2 hours of EGDB played through 256 amplifier settings | Recorded per string | 135 GB | CC BY 4.0 on this record | **Ask first**: it is made from EGDB, whose own [page](https://ss12f32v.github.io/Guitar-Transcription/) states no license |
| [AG-PT-set](https://zenodo.org/records/10159492) | Acoustic steel-string, 10 labeled hours of single notes by technique | Not stated; labels are note starts and techniques | 6.8 GB | CC BY 4.0 | Yes, but of little use: no chords or music |
| [EG-IPT](https://zenodo.org/records/15205644) | Electric, 28 hours of single notes by technique | Not stated | 23.8 GB | CC BY 4.0 | Yes, but of little use: single notes only |
| [GAPS](https://aim-qmul.github.io/GAPS/) | Classical nylon-string, 14 hours, 300 performances from YouTube | Scores and notes | Not checked | **Conflicting**, see below | **No**, unless the authors and performers agree |
| [SynthTab](https://github.com/yongyizang/SynthTab) | Computer-made audio from DadaGP tabs, about 13,000 hours | Yes | Almost 2 TB | CC BY-NC 4.0 | **No** (non-commercial) |
| [IDMT-SMT-Guitar](https://zenodo.org/records/7544110) | Electric and acoustic: notes, licks, short pieces | Yes, in part | 1.3 GB | CC BY-NC-ND 4.0 | **No** (non-commercial, no changed versions) |
| [GOAT](https://arxiv.org/abs/2509.22655) | Electric, 5.9 hours with tabs, partly covers of popular songs | Yes | Not stated | On request, research only | **No** |
| [DadaGP](https://github.com/dada-bots/dadaGP) | 26,181 Guitar Pro tabs, no audio | Yes | Not stated | The code is MIT. The data is given on request "for research purposes" | **No**, not without a written agreement |

CC BY 4.0 allows commercial use and changed versions, if the app or its site names the authors, links the license and says what was changed. A license covers only what
its giver owns: none of these records says that every right in the music was cleared.

## The guitar model already in the pipeline

`note_model.py` (approved on 2026-12-26, merged in #238, not deployed to Cloud Run) uses `guitar-gaps.pth`. What its sources say does not agree:

| Source | What it says |
| --- | --- |
| [The weights](https://huggingface.co/xavriley/midi-transcription-models) | MIT, which allows commercial use |
| [GAPS on Hugging Face](https://huggingface.co/datasets/xavriley/GAPS), with audio | MIT |
| [GAPS on Zenodo](https://zenodo.org/records/17152440), without audio | CC BY-NC-SA 4.0 (non-commercial) |
| [The GAPS project page](https://aim-qmul.github.io/GAPS/) | "GAPS may be used only for non-commercial research purposes" |
| [The GAPS paper](https://arxiv.org/html/2408.08653v2) | Calls its use of YouTube recordings fair use or fair dealing for research, and says further use may need permission from performers, composers or copyright holders |

The file we use is tagged MIT by the person who trained it. Whether the limits on the training recordings reach a model trained on them is an open legal question that this
record cannot answer. For a class project the risk looks small. For an app that earns money it should be settled first.

Other files in that repository do not avoid the question. `guitar-fl.pth` seems, from its name, to be trained on the François Leduc transcriptions, whose scores were
bought from a commercial source (GAPS paper, table 1).

The bass model was trained on [FiloBass](https://zenodo.org/records/10069709). Its record says CC BY 4.0. Who owns the recordings behind it was not checked. The terms of the
data behind Demucs and madmom were not checked either.

## Recommendation (not the decision)

1. **Approve GuitarSet and Guitar-TECHS** for training, and EGSet12 for testing only. GuitarSet matches the "acoustic first" order.
2. **Do not use** SynthTab, IDMT-SMT-Guitar, GOAT, DadaGP or the GAPS recordings.
3. **Ask the GAPS authors**, in writing, whether `guitar-gaps.pth` may be used in a commercial app, before the app charges money. Keep the model until then.
4. **The way out if they say no:** train the same network on GuitarSet and Guitar-TECHS (#218). About 8 hours of audio is less than the 14 hours of GAPS, so it may well be less
   accurate. That is not known until it is tried. It must not start from `guitar-gaps.pth`, which would carry the question along.

Neither approved set contains full-band songs, which is what users upload. A model that does well on them can still do badly on the benchmark.

## Decision

Open. When it is made, record the approved datasets and the date here. The loaders in `pipeline/tools/` follow the approval (#217).
