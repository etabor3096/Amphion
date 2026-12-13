"""How well the low-confidence flags pick out the wrong notes and chords (P6-01, OQ-01, RC-10).

    python benchmark/calibrate_confidence.py --results-dir results/              # the tuning songs: the tables around
                                                                                 # the thresholds, and what the rule picks
    python benchmark/calibrate_confidence.py --results-dir results/ --held-out   # the held-out songs, at the thresholds
                                                                                 # in the config (score these once)

`results/<song id>.json` is what `python -m amphion_pipeline <audio> -o <file>` writes, as for `score.py`. The thresholds
the app and the service use are in `pipeline/confidence.json`; this script only reads them.

A note or chord is flagged when its `confidence` is below its threshold (a chord with no confidence is never flagged).
One note threshold covers guitar and bass, as in the app.

* A detected note is **wrong** when `score.py` does not match it to a reference note: no reference note with the same
  pitch starts within 50 ms. A matched note on another string or fret is reported apart ("position"), because the same
  pitch can be played in more than one right place (benchmark/README.md, Tuning).
* Chords are judged per beat, as `score.py` scores them: every reference beat that has a reference chord and where the
  pipeline shows a chord. The beat is wrong when the two chords differ, and flagged when the pipeline's chord there is.
  A beat where the pipeline shows no chord is wrong in `score.py` but has nothing to flag, so it is left out here.

Precision is the share of flagged items that were wrong (how often a "?" is right to be there). Recall is the share of
wrong items that were flagged.

The rule (`choose_threshold`): the highest threshold on the grid at which at least `TARGET_PRECISION` of the flagged items
were wrong, on the tuning songs pooled and on their uploads and their mic recordings each. Calibration uses the tuning
songs only (`TUNING_SONGS`, benchmark/README.md). The held-out songs are scored once, at the thresholds already chosen,
and never used to choose them.
"""
from __future__ import annotations

import argparse
import json
import sys
from dataclasses import dataclass
from pathlib import Path

import mir_eval
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from score import INPUTS, ONSET_TOLERANCE, PITCH_TOLERANCE_CENTS, _arrays, _chord_at, _chord_key, pct  # noqa: E402

CONFIG = HERE.parent / "pipeline" / "confidence.json"
# The 3 proof-of-concept songs the pipeline was tuned on (benchmark/README.md, "Tuning"). Every other song is held out.
TUNING_SONGS = ("know-your-name", "with-rob-as-my-witness", "maple-syrup")
GRID = tuple(round(0.05 * i, 2) for i in range(1, 20))  # 0.05 to 0.95
TARGET_PRECISION = 0.6  # "flagged items are mostly wrong ones" (#79), with a margin over a coin flip
MIN_FLAGGED = 20  # a threshold that flags fewer items than this, pooled, says too little to choose on


@dataclass(frozen=True)
class Item:
    """One detected note, or one reference beat where the pipeline shows a chord."""

    song: str
    input: str  # "upload" or "mic"
    confidence: float
    wrong: bool
    position_wrong: bool = False  # notes only: matched, but on another string or fret


def note_items(song: str, input_type: str, reference_notes: list[dict], detected_notes: list[dict]) -> list[Item]:
    """Every detected note, and whether `score.py`'s rule matched it (pitch equal, onset within 50 ms)."""
    matched: dict[int, dict] = {}
    if reference_notes and detected_notes:
        ref_intervals, ref_hz = _arrays(reference_notes)
        det_intervals, det_hz = _arrays(detected_notes)
        pairs = mir_eval.transcription.match_notes(
            ref_intervals, ref_hz, det_intervals, det_hz,
            onset_tolerance=ONSET_TOLERANCE, pitch_tolerance=PITCH_TOLERANCE_CENTS, offset_ratio=None,
        )
        matched = {det: reference_notes[ref] for ref, det in pairs}
    items = []
    for index, note in enumerate(detected_notes):
        ref = matched.get(index)
        position_wrong = ref is not None and (ref["string"], ref["fret"]) != (note["string"], note["fret"])
        items.append(Item(song, input_type, float(note["confidence"]), ref is None, position_wrong))
    return items


def chord_items(song: str, input_type: str, reference: dict, detected: dict) -> list[Item]:
    """Every reference beat with a reference chord and a scored pipeline chord, with that chord's confidence."""
    beats = np.array(reference["beats"], dtype=float)
    if not len(beats):
        return []

    def lookup(chords: list[dict], value) -> list:
        ordered = sorted(chords, key=lambda c: c["startTime"])
        starts = np.array([c["startTime"] for c in ordered], dtype=float)
        ends = np.array([c["endTime"] for c in ordered], dtype=float)
        return _chord_at(beats, starts, ends, [value(c) for c in ordered])

    expected = lookup(reference["chords"], lambda c: _chord_key(c["name"]))
    found = lookup(detected["chords"], lambda c: (_chord_key(c["name"]), c["confidence"]))
    return [
        Item(song, input_type, float(got[1]), want != got[0])
        for want, got in zip(expected, found)
        if want is not None and got is not None and got[1] is not None
    ]


@dataclass
class FlagStats:
    items: int
    wrong: int
    flagged: int
    flagged_wrong: int

    @property
    def precision(self) -> float | None:
        return self.flagged_wrong / self.flagged if self.flagged else None

    @property
    def recall(self) -> float | None:
        return self.flagged_wrong / self.wrong if self.wrong else None

    @property
    def flagged_share(self) -> float | None:
        return self.flagged / self.items if self.items else None


def flag_stats(items: list[Item], threshold: float, position_counts: bool = False) -> FlagStats:
    """Flag every item below `threshold`. With `position_counts`, a note on the wrong string or fret is also wrong."""
    wrong = [i.wrong or (position_counts and i.position_wrong) for i in items]
    flagged = [i.confidence < threshold for i in items]
    return FlagStats(len(items), sum(wrong), sum(flagged), sum(w and f for w, f in zip(wrong, flagged)))


def _meets(items: list[Item], threshold: float, target: float) -> bool:
    pooled = flag_stats(items, threshold)
    if pooled.flagged < MIN_FLAGGED or pooled.precision < target:
        return False
    for input_type in INPUTS:
        group = flag_stats([i for i in items if i.input == input_type], threshold)
        if group.flagged and group.precision < target:
            return False
    return True


def choose_threshold(items: list[Item], target: float = TARGET_PRECISION, grid=GRID) -> float | None:
    """The highest grid threshold whose flags are at least `target` precise pooled and for each input type."""
    good = [t for t in grid if _meets(items, t, target)]
    return max(good) if good else None


# ----------------------------------------------------------------------------------------------------------------------
# Running it
# ----------------------------------------------------------------------------------------------------------------------


def load_config(path: Path = CONFIG) -> dict[str, float]:
    config = json.loads(path.read_text())
    return {"note": float(config["noteThreshold"]), "chord": float(config["chordThreshold"])}


def collect(manifest_path: Path, results_dir: Path, song_ids: list[str]) -> tuple[dict[str, list[Item]], dict]:
    """Items per kind ("guitar", "bass", "chords") over the chosen songs, and each song's manifest entry."""
    manifest = json.loads(manifest_path.read_text())
    songs = {s["id"]: s for s in manifest["songs"] if s["id"] in song_ids}
    items: dict[str, list[Item]] = {"guitar": [], "bass": [], "chords": []}
    for song_id, song in songs.items():
        reference = json.loads((manifest_path.parent / song["reference"]).read_text())
        path = results_dir / f"{song_id}.json"
        if not path.is_file():
            raise SystemExit(f"error: {path} is missing: run the pipeline on {song['audioFile']} and write its result there")
        detected = json.loads(path.read_text())
        if detected["audioSha256"] != song["audioSha256"]:
            raise SystemExit(f"error: {path} was made from a different audio file than {song['audioFile']}")
        for part in ("guitar", "bass"):
            if part in song["instruments"]:
                found = detected[part]["notes"] if detected.get(part) else []
                items[part] += note_items(song_id, song["input"], reference[part]["notes"], found)
        items["chords"] += chord_items(song_id, song["input"], reference, detected)
    return items, songs


def _table(items: list[Item], thresholds: list[float], chosen: float) -> list[str]:
    lines = [
        "| Threshold | Flagged | Share flagged | Precision | Recall | Precision, uploads | Precision, mic |",
        "| ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for t in thresholds:
        s = flag_stats(items, t)
        by_input = [flag_stats([i for i in items if i.input == x], t).precision for x in INPUTS]
        cells = [f"{t:.2f}", str(s.flagged), pct(s.flagged_share), pct(s.precision), pct(s.recall), *map(pct, by_input)]
        if abs(t - chosen) < 1e-9:
            cells = [f"**{c}**" for c in cells]
        lines.append("| " + " | ".join(cells) + " |")
    return lines


def _per_song(items: list[Item], songs: dict, threshold: float) -> list[str]:
    lines = ["| Song | Input | Items | Wrong | Flagged | Precision | Recall |", "| --- | --- | ---: | ---: | ---: | ---: | ---: |"]
    for song_id, song in songs.items():
        mine = [i for i in items if i.song == song_id]
        if mine:
            s = flag_stats(mine, threshold)
            lines.append(f"| {song['title']} | {song['input']} | {s.items} | {s.wrong} | {s.flagged} | {pct(s.precision)} | {pct(s.recall)} |")
    return lines


def render(items: dict[str, list[Item]], songs: dict, thresholds: dict[str, float], held_out: bool) -> str:
    title = "held-out songs, scored once at the configured thresholds" if held_out else "tuning songs"
    lines = [f"## Confidence flags, {title}", "", "Songs: " + ", ".join(s["title"] for s in songs.values()) + ".", ""]
    kinds = [
        ("Notes, guitar and bass together", items["guitar"] + items["bass"], "note"),
        ("Guitar notes", items["guitar"], "note"),
        ("Bass notes", items["bass"], "note"),
        ("Chords (beats with a chord shown)", items["chords"], "chord"),
    ]
    for label, list_, which in kinds:
        if not list_:
            continue
        chosen = thresholds[which]
        s = flag_stats(list_, chosen)
        lines += [f"### {label}: {which} threshold {chosen}", "",
                  f"{s.items} items, {s.wrong} wrong ({pct(s.wrong / s.items)}): flagging at random would be right that often.", ""]
        grid = [chosen] if held_out else sorted({*(t for t in GRID if abs(t - chosen) <= 0.15 + 1e-9), chosen})
        lines += _table(list_, grid, chosen)
        lines += ["", f"Per song at {chosen}:", ""] + _per_song(list_, songs, chosen)
        if which == "note":
            p = flag_stats(list_, chosen, position_counts=True)
            lines += ["", f"Also counting a matched note on another string or fret as wrong: {p.wrong} wrong, precision "
                      f"{pct(p.precision)}, recall {pct(p.recall)}."]
        lines.append("")
    if not held_out:
        lines += ["### What the rule picks", "",
                  f"The highest threshold on the grid at which at least {TARGET_PRECISION:.0%} of the flagged items were wrong, "
                  f"pooled and for the uploads and the mic recordings each, with at least {MIN_FLAGGED} flagged:", "",
                  f"- notes, guitar and bass together: {choose_threshold(items['guitar'] + items['bass'])}",
                  f"- guitar notes alone: {choose_threshold(items['guitar'])}",
                  f"- bass notes alone: {choose_threshold(items['bass'])}",
                  f"- chords: {choose_threshold(items['chords'])}", ""]
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--results-dir", type=Path, required=True)
    parser.add_argument("--held-out", action="store_true", help="score the held-out songs at the configured thresholds")
    parser.add_argument("--manifest", type=Path, default=HERE / "manifest.json")
    parser.add_argument("--config", type=Path, default=CONFIG)
    parser.add_argument("--out", type=Path, help="also write the tables to this file")
    args = parser.parse_args(argv)

    manifest = json.loads(args.manifest.read_text())
    ids = [s["id"] for s in manifest["songs"] if (s["id"] in TUNING_SONGS) != args.held_out]
    items, songs = collect(args.manifest, args.results_dir, ids)
    report = render(items, songs, load_config(args.config), args.held_out)
    if args.out:
        args.out.write_text(report)
    print(report)
    return 0


if __name__ == "__main__":
    sys.exit(main())
