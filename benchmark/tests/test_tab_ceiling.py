"""benchmark/tools/tab_ceiling.py on made-up parts."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))

import tab_ceiling  # noqa: E402

STANDARD = (64, 59, 55, 50, 45, 40)


def part(tuning, positions):
    """One note every half second at the given (string, fret) positions."""
    return [
        {"id": f"guitar-{i}", "startTime": i * 0.5, "duration": 0.4, "string": s, "fret": f, "pitch": tuning[s - 1] + f, "confidence": 1.0, "edited": False}
        for i, (s, f) in enumerate(positions)
    ]


def test_the_tuning_is_read_off_the_reference_and_unused_strings_stay_standard():
    dropped = (64, 59, 55, 50, 45, 38)
    assert tab_ceiling.true_tuning(part(dropped, [(6, 0), (6, 2), (5, 2)]), "guitar") == dropped


def test_a_song_a_semitone_down_is_recovered_by_the_shift_and_by_its_tuning():
    flat = tuple(p - 1 for p in STANDARD)
    notes = part(flat, [(6, 1), (6, 3), (5, 1), (5, 3), (4, 1), (4, 3)] * 3)
    shift, tuning, counts = tab_ceiling.measure(notes, notes, "guitar")
    assert shift == -1 and tuning == STANDARD[:3] + flat[3:]  # the three thin strings are never played
    assert counts["standard"].both_ok == counts["detected"].both_ok == 0
    assert counts["shifted"].both_ok == counts["true"].both_ok == counts["detected, true"].both_ok == len(notes)


def test_the_assigner_is_left_as_it_was_and_the_notes_are_not_changed():
    before = tab_ceiling.tab_assign.OPEN_STRING_PITCHES
    notes = part(STANDARD, [(6, 3)])
    tab_ceiling.assign(notes, "guitar", tuning=(1, 2, 3, 4, 5, 6))
    assert tab_ceiling.tab_assign.OPEN_STRING_PITCHES is before and notes[0]["string"] == 6
