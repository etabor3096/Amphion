"""Tests for the tab text parser (tools/make_reference/tabtext.py): tunings, capo and bar lengths."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools" / "make_reference"))
import tabtext  # noqa: E402


def parse(tmp_path, text, inst="guitar"):
    path = tmp_path / "tab.txt"
    path.write_text(text)
    return tabtext.parse(path, inst)


def test_standard_tuning_pitches(tmp_path):
    _, notes = parse(tmp_path, "bpm 1 = 100\n1: E0:q B1:q G0:h\n")
    assert [n["pitch"] for n in notes] == [40, 60, 55]
    assert [(n["string"], n["fret"]) for n in notes] == [(6, 0), (2, 1), (3, 0)]


def test_a_tuning_line_changes_the_open_strings(tmp_path):
    text = "bpm 1 = 100\ntuning E=41 B=60\n1: E0:q E2:q B0:q B3:q\n"
    _, notes = parse(tmp_path, text)
    assert [n["pitch"] for n in notes] == [41, 43, 60, 63]


def test_a_capo_raises_the_pitch_and_keeps_the_neck_fret(tmp_path):
    _, notes = parse(tmp_path, "bpm 1 = 100\ncapo 9\n1: e0:q e2:q r:h\n")
    assert [n["pitch"] for n in notes] == [73, 75]
    assert [n["fret"] for n in notes] == [9, 11]


def test_a_tuning_line_for_a_string_the_instrument_lacks_fails(tmp_path):
    try:
        parse(tmp_path, "tuning e=64\n1: G0:w\n", inst="bass")
    except ValueError as error:
        assert "no string" in str(error)
    else:
        raise AssertionError("expected a ValueError")


def test_bars_add_up_and_copies_follow(tmp_path):
    bars, notes = parse(tmp_path, "bpm 1 = 120\n1: A0:q A2:q A0:h\n2: =1\n3-4: R4\n", inst="bass")
    assert [round(b[2], 3) for b in bars] == [4.0, 4.0, 4.0, 4.0]
    assert len(notes) == 6
