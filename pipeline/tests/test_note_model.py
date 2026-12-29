"""The guitar and bass note model (note_model.py): shape, pitch, timing, range, and how activations become notes."""
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import pytest
import soundfile as sf
import torch

from amphion_pipeline import note_model
from amphion_pipeline.bass_notes import choose_bass_notes
from amphion_pipeline.note_model import transcribe_file
from conftest import SR, _pluck


def _note_file(path, freq, starts, seconds=2.0):
    clip = np.zeros(int(SR * seconds))
    for start in starts:
        i = int(start * SR)
        tone = _pluck(freq, 0.6)[: len(clip) - i]
        clip[i : i + len(tone)] += tone
    sf.write(path, clip / np.abs(clip).max() * 0.8, SR)
    return path


@pytest.mark.parametrize("instrument, freq, pitch", [("guitar", 220.0, 57), ("bass", 82.41, 40)])
def test_plucks_become_notes_at_the_right_pitch_and_time(tmp_path, instrument, freq, pitch):
    notes = transcribe_file(_note_file(tmp_path / "plucks.wav", freq, [0.4, 1.2]), instrument)
    right = [n for n in notes if n["pitch"] == pitch]
    assert [n["startTime"] for n in right] == pytest.approx([0.4, 1.2], abs=0.05)
    for n in notes:
        assert set(n) == {"id", "startTime", "duration", "string", "fret", "pitch", "confidence", "edited"}
        assert n["string"] is None and n["fret"] is None  # filled in by P1-05, not here
        assert n["edited"] is False and 0.0 <= n["confidence"] <= 1.0 and n["duration"] > 0
    assert [n["startTime"] for n in notes] == sorted(n["startTime"] for n in notes)
    assert [n["id"] for n in notes] == [f"{instrument}-{i}" for i in range(len(notes))]


def test_silence_has_no_notes(tmp_path):
    sf.write(tmp_path / "silence.wav", np.zeros(SR), SR)
    assert transcribe_file(tmp_path / "silence.wav", "guitar") == []


def test_a_note_past_the_first_ten_seconds_keeps_its_song_time(tmp_path):
    """The part is read in overlapping 10-second pieces; their joins must not move or repeat a note."""
    notes = transcribe_file(_note_file(tmp_path / "long.wav", 220.0, [2.4, 7.5, 12.6, 17.0], seconds=18.0), "guitar")
    assert [n["startTime"] for n in notes if n["pitch"] == 57] == pytest.approx([2.4, 7.5, 12.6, 17.0], abs=0.05)


def test_a_stretch_with_its_context_gives_the_same_features_as_the_whole():
    """What lets two overlapping pieces share their convolutions (_activations)."""
    model = note_model._model("guitar")
    frames = torch.randn(1, 1, 300, 229, generator=torch.Generator().manual_seed(0))
    with torch.inference_mode():
        whole = model.features(frames)[:, 100:200]
        part = model.features(frames[:, :, 100 - note_model.CONTEXT : 200 + note_model.CONTEXT])[:, note_model.CONTEXT : -note_model.CONTEXT]
        too_little = model.features(frames[:, :, 100:200])
    assert torch.allclose(part, whole, atol=1e-3)
    assert not torch.allclose(too_little, whole, atol=1e-3)


def test_both_models_can_load_at_the_same_time():
    """The pipeline finds guitar and bass notes in two threads."""
    paths = [note_model.weights_path(instrument) for instrument in ("guitar", "bass")] * 3
    with ThreadPoolExecutor(max_workers=6) as pool:
        assert all("bn0.weight" in weights for weights in pool.map(note_model._load_weights, paths))


def test_a_note_still_ringing_when_the_song_ends_stops_there(monkeypatch):
    activations = np.zeros((3, 1000, 88))
    activations[0, 98:103, 57 - note_model.LOWEST_PITCH] = [0.3, 0.6, 0.9, 0.6, 0.3]
    activations[2, 100:400, 57 - note_model.LOWEST_PITCH] = 0.8
    monkeypatch.setattr(note_model, "_activations", lambda *_: activations)
    (note,) = note_model.transcribe(np.zeros(2 * note_model.SAMPLE_RATE, dtype=np.float32), "guitar")
    assert (note["startTime"], note["duration"]) == (1.0, 1.0)


@pytest.mark.parametrize("instrument, usual, lower", [("guitar", 40, 38), ("bass", 28, 27)])
def test_the_model_listens_down_to_the_lowest_string(monkeypatch, instrument, usual, lower):
    activations = np.zeros((3, 200, 88))
    for pitch in (usual, lower):
        activations[0, 48:53, pitch - note_model.LOWEST_PITCH] = [0.3, 0.6, 0.9, 0.6, 0.3]
        activations[2, 50:90, pitch - note_model.LOWEST_PITCH] = 0.8
    monkeypatch.setattr(note_model, "_activations", lambda *_: activations)
    heard = lambda lowest: [n["pitch"] for n in note_model.transcribe(np.zeros(32000, dtype=np.float32), instrument, lowest)]
    assert heard(None) == heard(usual) == heard(usual + 1) == [usual]
    assert heard(lower) == [lower, usual]


def _outputs(frames=100):
    return {name: np.zeros(frames) for name in ("onset", "offset", "frame")}


def _bump(x, at, height, reach):
    for d in range(-reach, reach + 1):
        x[at + d] = height * (1 - abs(d) / (reach + 1))


def test_a_note_ends_when_its_frames_fade():
    x = _outputs()
    _bump(x["onset"], 20, 0.9, 3)
    x["frame"][20:50] = 0.8
    ((start, end, *_),) = note_model._notes_of_pitch(**x)
    assert (start, end) == (20, 50)


def test_a_pitch_struck_again_ends_the_note_before_it():
    x = _outputs()
    _bump(x["onset"], 20, 0.9, 3)
    _bump(x["onset"], 40, 0.9, 3)
    x["frame"][20:60] = 0.8
    assert [(start, end) for start, end, *_ in note_model._notes_of_pitch(**x)] == [(20, 39), (40, 60)]


def test_a_start_between_two_frames_is_read_to_better_than_a_frame():
    x = _outputs()
    x["onset"][18:23] = [0.3, 0.6, 0.9, 0.7, 0.4]  # a triangle whose top is a little after frame 20
    x["frame"][20:50] = 0.8
    ((start, *_),) = note_model._notes_of_pitch(**x)
    assert 20 < start < 20.5


def _notes(count):
    return [{"id": f"bass-{i}"} for i in range(count)]


def test_the_bass_model_is_used_unless_it_finds_far_fewer_notes_than_the_pitch_tracker():
    assert len(choose_bass_notes(_notes(90), _notes(100))) == 90
    assert len(choose_bass_notes(_notes(22), _notes(100))) == 100
    assert choose_bass_notes(_notes(5), []) == _notes(5)
    assert choose_bass_notes([], []) == []
