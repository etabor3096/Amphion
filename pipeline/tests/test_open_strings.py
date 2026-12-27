"""#225: the tuning the user gives."""
import pytest

from amphion_pipeline import cli, notes, run
from amphion_pipeline.open_strings import check_open_strings, parse_tuning
from amphion_pipeline.tab_assign import assign_strings_and_frets
from amphion_pipeline.tab_weights import OPEN_STRING_PITCHES

LA_JOLLA = (64, 60, 55, 48, 45, 41)  # F A C G C E


def place(pitches, tuning, instrument="guitar"):
    made = [{"id": str(i), "startTime": float(i), "duration": 0.5, "pitch": p, "string": None, "fret": None} for i, p in enumerate(pitches)]
    return [(n["string"], n["fret"]) for n in assign_strings_and_frets(made, instrument, open_pitches=tuning)]


def test_names_are_read_thickest_string_first():
    assert parse_tuning("E2 A2 D3 G3 B3 E4") == OPEN_STRING_PITCHES["guitar"]
    assert parse_tuning("F2 A2 C3 G3 C4 E4") == LA_JOLLA
    assert parse_tuning("D#1 G#1 C#2 F#2") == (42, 37, 32, 27)


def test_a_half_step_down_plays_the_same_shapes_one_semitone_lower():
    standard = [40, 43, 45, 50, 52, 57, 64]
    flat = tuple(p - 1 for p in OPEN_STRING_PITCHES["guitar"])
    assert place([p - 1 for p in standard], flat) == place(standard, None)


def test_an_alternate_tuning_uses_its_own_open_strings():
    assert place(LA_JOLLA, LA_JOLLA) == [(s, 0) for s in range(1, 7)]


def test_a_note_below_standard_tuning_gets_a_position_on_a_lower_string():
    assert place([38], None) == [(None, None)]
    assert place([38], (64, 59, 55, 50, 45, 38)) == [(6, 0)]


def test_instruments_left_out_are_standard():
    assert check_open_strings(None) == check_open_strings({}) == OPEN_STRING_PITCHES
    assert check_open_strings({"guitar": list(LA_JOLLA)}) == {"guitar": LA_JOLLA, "bass": OPEN_STRING_PITCHES["bass"]}


@pytest.mark.parametrize(
    "given",
    [{"guitar": [64, 59, 55, 50, 45]}, {"guitar": [64, 59, 55, 50, 45, 90]}, {"guitar": [64, 59, 55, 50, 45, 40.5]},
     {"guitar": [64, 59, 55, 50, 45, True]}, {"guitar": None}, {"guitar": "EADGBE"}, {"bass": [38, 33, 28, 21]}, {"banjo": [62, 59, 55, 50]}],
)
def test_a_tuning_that_makes_no_sense_is_refused_before_any_work(given, monkeypatch):
    monkeypatch.setattr(run, "load_audio", lambda *_: pytest.fail("the audio was read"))
    with pytest.raises(ValueError):
        run.analyze("song.wav", open_strings=given)


@pytest.mark.parametrize("lowest, expected", [(None, 75.0), (40, 75.0), (36, 65.41)])
def test_the_guitar_note_finder_listens_down_to_the_lowest_string(lowest, expected, monkeypatch):
    heard = {}
    monkeypatch.setattr(notes, "predict", lambda *_, **options: heard.update(options) or (None, None, []))
    notes.detect_notes("guitar.wav", "guitar", lowest)
    assert heard["minimum_frequency"] == pytest.approx(expected, abs=0.01)


def test_the_command_line_passes_the_tuning_on(monkeypatch, tmp_path):
    song = tmp_path / "song.wav"
    song.touch()
    given = {}
    monkeypatch.setattr(cli, "analyze", lambda *_, **options: given.update(options) or {})
    assert cli.main([str(song), "-o", str(tmp_path / "r.json"), "--guitar-tuning", "D2 A2 D3 G3 B3 E4"]) == 0
    assert given["open_strings"] == {"guitar": (64, 59, 55, 50, 45, 38)}


@pytest.mark.parametrize("text, message", [("D2 nonsense", "not a list of note names: 'D2 nonsense'"), ("", "no strings given")])
def test_the_command_line_says_what_is_wrong_with_a_tuning(text, message, capsys):
    with pytest.raises(SystemExit):
        cli.main(["song.wav", "--guitar-tuning", text])
    assert message in capsys.readouterr().err


def test_the_bass_note_finder_hears_the_lowest_string_allowed():
    import librosa

    from amphion_pipeline import bass_notes
    from amphion_pipeline.open_strings import LOWEST_PITCH

    assert LOWEST_PITCH["bass"] == librosa.note_to_midi(bass_notes.LOWEST)
