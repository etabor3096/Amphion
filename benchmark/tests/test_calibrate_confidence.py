"""Tests for the confidence-flag calibration (P6-01, OQ-01)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import calibrate_confidence as cc  # noqa: E402


def note(start, pitch=64, string=1, fret=0, confidence=0.5):
    return {"id": "n", "startTime": start, "duration": 0.5, "string": string, "fret": fret, "pitch": pitch,
            "confidence": confidence, "edited": False}


def chord(start, end, name, confidence=None):
    return {"id": "c", "startTime": start, "endTime": end, "name": name, "confidence": confidence, "edited": False}


def test_a_note_is_wrong_when_the_scorer_does_not_match_it():
    reference = [note(0.0, 64), note(1.0, 67, string=1, fret=3)]
    detected = [
        note(0.01, 64, confidence=0.9),  # matched, right place
        note(1.0, 67, string=2, fret=8, confidence=0.8),  # matched, another place
        note(2.0, 60, confidence=0.2),  # nothing there
        note(0.2, 64, confidence=0.3),  # right pitch, 200 ms late, and the reference note is taken
    ]
    items = cc.note_items("s", "upload", reference, detected)
    assert [i.wrong for i in items] == [False, False, True, True]
    assert [i.position_wrong for i in items] == [False, True, False, False]
    assert [i.confidence for i in items] == [0.9, 0.8, 0.2, 0.3]


def test_chords_are_judged_on_the_reference_beats_where_a_scored_chord_is_shown():
    reference = {"beats": [0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0], "chords": [chord(0, 2, "E"), chord(2, 5, "A"), chord(6, 7, "D")]}
    detected = {"chords": [chord(0, 1.5, "E", 0.9), chord(1.5, 3.5, "Bb", 0.4), chord(3.5, 5.5, "A", None)]}
    items = cc.chord_items("s", "mic", reference, detected)
    # Beats 0 and 1: E, right. Beats 2 and 3: Bb against A, wrong. Beat 4: a chord with no score, left out.
    # Beat 5: no reference chord. Beat 6: no chord shown, so nothing to flag.
    assert [(i.confidence, i.wrong) for i in items] == [(0.9, False), (0.9, False), (0.4, True), (0.4, True)]


def test_flag_stats_count_precision_and_recall():
    items = [cc.Item("s", "upload", c, w) for c, w in [(0.1, True), (0.2, False), (0.3, True), (0.8, True), (0.9, False)]]
    s = cc.flag_stats(items, 0.35)
    assert (s.items, s.wrong, s.flagged, s.flagged_wrong) == (5, 3, 3, 2)
    assert s.precision == 2 / 3 and s.recall == 2 / 3
    assert cc.flag_stats(items, 0.1).flagged == 0  # strictly below the threshold
    assert cc.flag_stats(items, 0.05).precision is None


def test_the_rule_picks_the_highest_threshold_that_is_precise_enough_for_every_input():
    # Uploads: low confidence is wrong. Mic: wrong below 0.5, right above it.
    items = [cc.Item("u", "upload", 0.1 + 0.01 * k, True) for k in range(30)]
    items += [cc.Item("u", "upload", 0.9, False) for _ in range(30)]
    items += [cc.Item("m", "mic", 0.2 + 0.01 * k, True) for k in range(30)]
    items += [cc.Item("m", "mic", 0.6, False) for _ in range(30)]
    assert cc.choose_threshold(items) == 0.6  # at 0.65 the mic's 0.6 notes are flagged too: 50% precision
    assert cc.choose_threshold(items[:5]) is None  # too few to choose on


def test_the_config_holds_both_thresholds():
    config = cc.load_config()
    assert set(config) == {"note", "chord"}
    assert all(0 < v < 1 for v in config.values())
