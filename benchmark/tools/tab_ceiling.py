"""How good is the string and fret step on its own? (#208) It gives `tab_assign.py` the reference's own notes, with their
string and fret removed, and scores what it chooses. No audio, no model, and no change to the assigner or its weights.

    python benchmark/tools/tab_ceiling.py --results-dir results/ --out benchmark/reports/<date>-tab-ceiling.md

Three tunings are tried:

* standard: what the pipeline assumes today.
* shifted: the whole instrument moved by the song's most common fret offset (as in #202, here measured on perfect notes), as a capo or tuning down does.
* true: each string's own tuning, read off the reference (pitch minus fret). It is the most a tuning fix could give.

`--results-dir` holds the pipeline's own results. They are scored the same way in all three tunings, to show what
is left once real detected notes go in. The tuning is read from the answer sheet here, so none of this is a pipeline score.
"""
from __future__ import annotations

import argparse
import json
import logging
import sys
from collections import Counter
from contextlib import contextmanager
from pathlib import Path

BENCHMARK = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(BENCHMARK), str(BENCHMARK.parent / "pipeline")]

import score  # noqa: E402
from amphion_pipeline import tab_assign  # noqa: E402


def true_tuning(notes: list[dict], instrument: str) -> tuple[int, ...]:
    """The open pitch of each string, thinnest first. A string the reference never uses keeps its standard pitch."""
    standard = tab_assign.OPEN_STRING_PITCHES[instrument]
    seen = [Counter(n["pitch"] - n["fret"] for n in notes if n["string"] == string) for string in range(1, len(standard) + 1)]
    return tuple(c.most_common(1)[0][0] if c else pitch for c, pitch in zip(seen, standard))


@contextmanager
def _tuned(instrument: str, tuning: tuple[int, ...]):
    saved = tab_assign.OPEN_STRING_PITCHES
    tab_assign.OPEN_STRING_PITCHES = {**saved, instrument: tuning}
    try:
        yield
    finally:
        tab_assign.OPEN_STRING_PITCHES = saved


def assign(notes: list[dict], instrument: str, shift: int = 0, tuning: tuple[int, ...] | None = None) -> list[dict]:
    """The notes with the positions the assigner chooses for them. Their own string and fret are not shown to it."""
    blank = [{**n, "string": None, "fret": None} for n in notes]
    with _tuned(instrument, tuning or tab_assign.OPEN_STRING_PITCHES[instrument]):
        return tab_assign.assign_strings_and_frets(blank, instrument, shift * 100.0)


def measure(reference: list[dict], detected: list[dict], instrument: str) -> tuple[int, tuple[int, ...], dict[str, score.NoteCounts]]:
    """(the shift, the true tuning, the counts of each run) for one part of one song."""
    tuning = true_tuning(reference, instrument)
    standard = score.score_notes(reference, assign(reference, instrument))
    offset = standard.common_offset()
    shift = offset[0] if offset else 0
    return shift, tuning, {
        "standard": standard,
        "shifted": score.score_notes(reference, assign(reference, instrument, shift)),
        "true": score.score_notes(reference, assign(reference, instrument, tuning=tuning)),
        "detected": score.score_notes(reference, assign(detected, instrument)),
        "detected, shifted": score.score_notes(reference, assign(detected, instrument, shift)),
        "detected, true": score.score_notes(reference, assign(detected, instrument, tuning=tuning)),
    }


_NAMES = ("C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B")


def _tuning_name(tuning: tuple[int, ...], instrument: str) -> str:
    if tuning == tuple(tab_assign.OPEN_STRING_PITCHES[instrument]):
        return "standard"
    return " ".join(_NAMES[pitch % 12] for pitch in reversed(tuning))


def render(rows: list[list], source: str) -> str:
    """`rows` holds [song, part, shift, tuning, counts by run], totals included (their shift and tuning are blank)."""
    runs = ("standard", "shifted", "true")
    lines = [
        "# String and fret: what the assigner can do with perfect notes", "",
        f"- Detected notes: `{source}`",
        "- Tuning and shift are read from the references, so this is a ceiling, not a pipeline score", "",
        "## Given the reference's own notes", "", "Each cell is string / fret / both, of all the reference's notes.", "",
    ]
    cells = lambda c: " / ".join(score.pct(v) for v in (c.string_accuracy, c.fret_accuracy, c.string_fret_accuracy))  # noqa: E731
    lines += score._table(
        ["Song", "Part", "True tuning, thickest first", "Shift", "Standard tuning", "Shifted", "True tuning"],
        [[song, part, tuning, shift, *(cells(counts[r]) for r in runs)] for song, part, shift, tuning, counts in rows],
    )
    lines += ["", "## Today's detected notes against the ceiling", "", "String and fret both right, and near position (#202): at most 4 frets from the reference, on any string.", ""]
    pair = lambda c: f"{score.pct(c.string_fret_accuracy)} / {score.pct(c.near_share)}"  # noqa: E731
    lines += score._table(
        ["Song", "Part", "Detected, standard tuning (today)", "Detected, shifted", "Detected, true tuning", "Perfect notes, standard", "Perfect notes, true tuning"],
        [[song, part, *(pair(counts[r]) for r in ("detected", "detected, shifted", "detected, true", "standard", "true"))] for song, part, _, _, counts in rows],
        text_columns=2,
    )
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--results-dir", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    logging.disable(logging.WARNING)  # the assigner warns about notes that do not fit, which a wrong tuning causes on purpose
    rows, groups = [], {}
    for song in json.loads((BENCHMARK / "manifest.json").read_text())["songs"]:
        reference = json.loads((BENCHMARK / song["reference"]).read_text())
        detected = json.loads((args.results_dir / f"{song['id']}.json").read_text())
        for part in song["instruments"]:
            shift, tuning, counts = measure(reference[part]["notes"], (detected[part] or {"notes": []})["notes"], part)
            rows.append([song["title"], part, f"{shift:+d}" if shift else "0", _tuning_name(tuning, part), counts])
            for where in ("all songs", "uploads" if song["input"] == "upload" else "mic recordings"):
                group = groups.setdefault((part, where), {run: score.NoteCounts() for run in counts})
                for run in counts:
                    group[run].add(counts[run])
    rows += [[f"**All: {where}**", part, "", "", counts] for (part, where), counts in sorted(groups.items(), key=lambda g: g[0], reverse=True)]
    args.out.write_text(render(rows, args.results_dir.name))
    print(args.out)


if __name__ == "__main__":
    main()
