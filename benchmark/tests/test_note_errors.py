"""Each cause in benchmark/tools/note_errors.py, on notes made for it."""
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "tools"))

import note_errors  # noqa: E402


def note(pitch, start, length=0.5, confidence=0.5):
    return {"pitch": pitch, "startTime": start, "duration": length, "confidence": confidence, "string": 1, "fret": 0}


@pytest.mark.parametrize(
    "pitch, start, cause",
    [
        (60, 1.08, "duplicate"),  # the matched note is at 1.0
        (64, 1.10, "near"),  # nothing matched the reference's 64
        (60, 1.30, "again"),
        (72, 1.00, "harmonic"),
        (79, 1.20, "harmonic"),  # 19 semitones up
        (48, 1.00, "octave"),
        (61, 1.00, "pitch"),
        (60, 3.00, "nothing"),
    ],
)
def test_the_cause_of_a_wrong_note(pitch, start, cause):
    causes = note_errors.sort_notes([note(60, 1.0), note(64, 1.0)], [note(60, 1.0), note(pitch, start)])
    assert causes.wrong == {cause: 1}


@pytest.mark.parametrize(
    "found, cause",
    [(note(60, 1.1), "near"), (note(60, 0.5, 1.0), "held"), (note(72, 1.0), "octave"), (note(61, 1.0), "nothing"), (note(60, 3.0), "nothing")],
)
def test_the_cause_of_a_missed_note(found, cause):
    assert note_errors.sort_notes([note(60, 1.0)], [found]).missed == {cause: 1}


def test_every_unmatched_note_has_one_cause_and_a_kind():
    reference = [note(60, 1.0), note(64, 1.0), note(67, 1.0), note(60, 2.0, 0.1)]
    causes = note_errors.sort_notes(reference, [note(60, 1.0, confidence=0.9), note(50, 5.0, confidence=0.2)])
    assert sum(causes.wrong.values()) == 1 and sum(causes.missed.values()) == 3
    assert causes.kinds == {"long": 3, "chord": 3, "short": 1, "single": 1}
    assert causes.missed_kinds == {"long": 2, "chord": 2, "short": 1, "single": 1}
    assert causes.confidence == {"right": [0.9], "wrong": [0.2], "near": []}


def test_a_part_that_was_not_detected_is_all_missed():
    assert note_errors.sort_notes([note(60, 1.0)], []).missed == {"nothing": 1}
