"""Sort the wrong and the missed notes by cause (#210). Reporting only: it changes no score and no pipeline output.

    python benchmark/tools/note_errors.py --results-dir results/ --out benchmark/reports/<date>-note-errors.md

It takes the same results folder as `score.py` and the same matches: a note is right when the pitch is right and it starts
within 50 ms. Every other note gets the FIRST cause that fits, in the order of `WRONG` or `MISSED` below. "Sounding" means the
other note started at most 50 ms after this one starts and has not ended yet.

References are not perfect either (some leave out a second guitar), so a "wrong" note can be a real one that the tab lacks.
"""
from __future__ import annotations

import argparse
import json
import sys
from collections import Counter
from pathlib import Path
from statistics import median

BENCHMARK = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BENCHMARK))

import score  # noqa: E402

NEAR_MISS = 0.150  # seconds: right pitch, but it starts 50 to 150 ms away
DUPLICATE = 0.100  # seconds from a matched note of the same pitch
HARMONICS = (12, 19, 24)  # semitones above the real note
CHORD_NOTES = 3  # this many reference notes starting together are a chord
SHORT, LONG = 0.15, 0.4  # seconds

WRONG = {
    "duplicate": "Duplicate: same pitch as a matched note, at most 100 ms away",
    "near": "Near miss: right pitch, starts 50 to 150 ms off",
    "again": "Late or repeated: right pitch while the reference note still sounds, more than 150 ms after its start",
    "harmonic": "Harmonic: 12, 19 or 24 semitones above a sounding reference note",
    "octave": "Wrong octave: any other octave of a sounding reference note",
    "pitch": "Wrong pitch: the reference has another note sounding",
    "nothing": "No reference note sounding: bleed or noise",
}
MISSED = {
    "near": "Near miss: right pitch, found 50 to 150 ms off",
    "held": "Not struck again: a detected note of the same pitch is still sounding",
    "octave": "Found in another octave",
    "nothing": "Not found at all",
}


def _sounding(notes: list[dict], time: float) -> list[dict]:
    return [n for n in notes if n["startTime"] - score.ONSET_TOLERANCE <= time < n["startTime"] + n["duration"]]


def _within(notes: list[dict], note: dict, seconds: float) -> list[dict]:
    """The notes of the same pitch that start at most `seconds` away."""
    return [n for n in notes if n["pitch"] == note["pitch"] and abs(n["startTime"] - note["startTime"]) <= seconds]


def wrong_cause(note: dict, reference: list[dict], matched: list[dict]) -> str:
    """Why a detected note has no reference note. `matched` holds the detected notes that do have one."""
    if _within(matched, note, DUPLICATE):
        return "duplicate"
    if _within(reference, note, NEAR_MISS):
        return "near"
    above = {note["pitch"] - n["pitch"] for n in _sounding(reference, note["startTime"])}
    if 0 in above:
        return "again"
    if above & set(HARMONICS):
        return "harmonic"
    if any(a % 12 == 0 for a in above):
        return "octave"
    return "pitch" if above else "nothing"


def missed_cause(note: dict, detected: list[dict]) -> str:
    """What was found where a reference note was missed."""
    if _within(detected, note, NEAR_MISS):
        return "near"
    apart = {n["pitch"] - note["pitch"] for n in _sounding(detected, note["startTime"])}
    if 0 in apart:
        return "held"
    return "octave" if any(a % 12 == 0 for a in apart) else "nothing"


class Causes:
    """The counts for one part of one song, or for a group of them."""

    def __init__(self) -> None:
        self.detected = self.reference = 0
        self.wrong, self.missed = Counter(), Counter()
        self.kinds, self.missed_kinds = Counter(), Counter()  # reference notes, and the missed ones, by length and chord
        self.confidence = {"right": [], "wrong": [], "near": []}  # "near": the detected note close to a missed one

    def add(self, other: "Causes") -> None:
        self.detected += other.detected
        self.reference += other.reference
        for name in ("wrong", "missed", "kinds", "missed_kinds"):
            getattr(self, name).update(getattr(other, name))
        for name, values in other.confidence.items():
            self.confidence[name] += values


def _kinds(note: dict, reference: list[dict]) -> list[str]:
    length = note["duration"]
    together = sum(abs(n["startTime"] - note["startTime"]) <= score.ONSET_TOLERANCE for n in reference)
    return [
        "short" if length < SHORT else "long" if length > LONG else "medium",
        "chord" if together >= CHORD_NOTES else "single",
    ]


def sort_notes(reference: list[dict], detected: list[dict]) -> Causes:
    causes = Causes()
    causes.reference, causes.detected = len(reference), len(detected)
    pairs = score.match_notes(reference, detected)
    found, right = {r for r, _ in pairs}, {d for _, d in pairs}
    matched = [detected[d] for d in sorted(right)]
    causes.confidence["right"] = [n["confidence"] for n in matched]
    for i, note in enumerate(detected):
        if i not in right:
            causes.wrong[wrong_cause(note, reference, matched)] += 1
            causes.confidence["wrong"].append(note["confidence"])
    for i, note in enumerate(reference):
        kinds = _kinds(note, reference)
        causes.kinds.update(kinds)
        if i not in found:
            causes.missed[missed_cause(note, detected)] += 1
            causes.missed_kinds.update(kinds)
            causes.confidence["near"] += [n["confidence"] for n in _within(detected, note, NEAR_MISS)[:1]]
    return causes


def render(rows: list[tuple[str, str, Causes]], source: str) -> str:
    """`rows` holds (name, part, counts), totals included."""
    lines = [
        "# Wrong and missed notes by cause", "", f"- Results: `{source}`",
        "- Each note has one cause, the first that fits, reading the columns from left to right",
        "- Shares are of the wrong (or missed) notes in that row", "",
    ]

    def table(title: str, causes: dict[str, str], pick, total) -> None:
        lines.extend([f"## {title}", "", *(f"- **{text.split(':')[0]}**{':' if ':' in text else ''}{text.partition(':')[2]}" for text in causes.values()), ""])
        body = []
        for name, part, c in rows:
            counts, notes = pick(c), sum(pick(c).values())
            body.append([name, part, f"{notes} of {total(c)}", *(score.pct(counts[k] / notes if notes else None) for k in causes)])
        lines.extend(score._table(["Song", "Part", "Notes", *(t.split(":")[0] for t in causes.values())], body, text_columns=2) + [""])

    table("Wrong notes (detected, not in the reference)", WRONG, lambda c: c.wrong, lambda c: c.detected)
    table("Missed notes (in the reference, not detected)", MISSED, lambda c: c.missed, lambda c: c.reference)

    lines += [
        "## Which reference notes are missed", "",
        f"The share of each kind that is missed. Short is under {SHORT * 1000:.0f} ms, long over {LONG * 1000:.0f} ms. A chord is {CHORD_NOTES} or more notes starting together.", "",
    ]
    kinds = ("short", "medium", "long", "single", "chord")
    body = [[name, part, *(f"{score.pct(c.missed_kinds[k] / c.kinds[k])} of {c.kinds[k]}" if c.kinds[k] else "n/a" for k in kinds)] for name, part, c in rows]
    lines += score._table(["Song", "Part", "Short", "Medium", "Long", "Single notes", "In chords"], body, text_columns=2)

    lines += ["", "## Confidence", "", "The median confidence of the right notes, the wrong notes, and the notes found 50 to 150 ms from a missed one.", ""]
    body = [[name, part, *(f"{median(v):.2f} ({len(v)})" if v else "n/a" for v in c.confidence.values())] for name, part, c in rows]
    lines += score._table(["Song", "Part", "Right", "Wrong", "Near a missed note"], body, text_columns=2)
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--results-dir", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    songs = json.loads((BENCHMARK / "manifest.json").read_text())["songs"]
    rows, groups = [], {}
    for song in songs:
        reference = json.loads((BENCHMARK / song["reference"]).read_text())
        detected = json.loads((args.results_dir / f"{song['id']}.json").read_text())
        for part in song["instruments"]:
            causes = sort_notes(reference[part]["notes"], (detected[part] or {"notes": []})["notes"])
            rows.append((song["title"], part, causes))
            for where in ("all songs", "uploads" if song["input"] == "upload" else "mic recordings"):
                groups.setdefault((part, where), Causes()).add(causes)
    rows += [(f"**All: {where}**", part, causes) for (part, where), causes in sorted(groups.items(), reverse=True)]
    args.out.write_text(render(rows, args.results_dir.name))
    print(args.out)


if __name__ == "__main__":
    main()
