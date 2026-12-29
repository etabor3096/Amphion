"""The guitar and bass note model (note_model.py): shape, pitch, timing, range, and how activations become notes."""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier

import numpy as np
import pytest
import soundfile as sf
import torch

from amphion_pipeline import note_model
from amphion_pipeline.bass_notes import choose_bass_notes
from amphion_pipeline.note_model import transcribe_file
from conftest import SR, _pluck

CPU = torch.device("cpu")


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
    model = note_model._model("guitar").frame_model
    frames = torch.randn(1, 1, 300, 229, generator=torch.Generator().manual_seed(0))
    with torch.inference_mode():
        whole = model.features(frames)[0, 100:200]
        part = model.features(frames[:, :, 100 - note_model.CONTEXT : 200 + note_model.CONTEXT])[0, note_model.CONTEXT : -note_model.CONTEXT]
        too_little = model.features(frames[:, :, 100:200])[0]
    assert torch.allclose(part, whole, atol=1e-3)
    assert not torch.allclose(too_little, whole, atol=1e-3)


def _plucks(seconds):
    rng = np.random.default_rng(0)
    audio = rng.normal(0, 0.002, int(seconds * note_model.SAMPLE_RATE)).astype(np.float32)
    for start, freq in zip(np.arange(0.3, seconds - 1, 0.7), [220.0, 110.0, 329.6, 146.8, 82.4] * 20):
        t = np.arange(note_model.SAMPLE_RATE) / note_model.SAMPLE_RATE
        i = int(start * note_model.SAMPLE_RATE)
        audio[i : i + len(t)] += (0.3 * np.sin(2 * np.pi * freq * t) * np.exp(-3 * t)).astype(np.float32)
    return audio


def _one_piece_at_a_time(instrument, audio):
    """What `_activations` works out, written the plain way: every normalization a step of its own, one 10-second piece after another."""
    model = note_model._Transcriber()
    weights = note_model._load_weights(note_model.weights_path(instrument))
    own = {k: v for k, v in weights.items() if not k.startswith(("spectrogram_extractor.", "logmel_extractor."))}
    model.load_state_dict({**own, "mel": weights["logmel_extractor.melW"], "window": model.window})
    model.eval()
    half, frames = note_model.SEGMENT // 2, note_model.SEGMENT // 2 // note_model.HOP
    pieces = max(1, 2 * int(np.ceil(len(audio) / note_model.SEGMENT)) - 1)
    padded = np.zeros((pieces + 1) * half, dtype=np.float32)
    padded[: len(audio)] = audio
    out = []
    with torch.inference_mode():
        spectrogram = model.spectrogram(torch.from_numpy(padded))[:, :, : (pieces + 1) * frames + note_model.CONTEXT]
        features = [network.features(spectrogram)[:, : (pieces + 1) * frames] for network in model.acoustic_models()]
        for i in range(pieces):
            part = [network(x[:, i * frames : (i + 2) * frames]) for network, x in zip(model.acoustic_models(), features)]
            onset = model.onsets(part[1], part[3])
            found = torch.cat((onset, part[2], model.frames(part[0], onset, part[2]))).numpy()
            out.append(found[:, 0 if i == 0 else frames // 2 : 2 * frames if i == pieces - 1 else 3 * frames // 2])
    return np.concatenate(out, axis=1)


@pytest.mark.parametrize("instrument, seconds", [("guitar", 4), ("guitar", 23), ("bass", 23)])  # one piece, then 5 in 3 batches
def test_the_fast_way_gives_the_same_numbers_as_the_plain_way(instrument, seconds, monkeypatch):
    monkeypatch.setenv("AMPHION_DEVICE", "cpu")
    monkeypatch.setattr(note_model, "BATCH", 2)
    audio = _plucks(seconds)
    expected = _one_piece_at_a_time(instrument, audio)
    assert expected.max() > 0.3  # there is something to compare
    np.testing.assert_allclose(note_model._activations(instrument, audio), expected, atol=1e-3)


def test_an_apple_gpu_gives_the_same_numbers_as_the_cpu(monkeypatch):
    pytest.importorskip("mlx")  # Apple only
    monkeypatch.setattr(note_model.log, "warning", lambda *_: pytest.fail("fell back to the CPU"))
    audio, found = _plucks(23), {}
    for device in ("cpu", "mlx"):
        monkeypatch.setenv("AMPHION_DEVICE", device)
        found[device] = note_model._activations("guitar", audio)
    np.testing.assert_allclose(found["mlx"], found["cpu"], atol=1e-3)


def test_a_gpu_that_fails_is_replaced_by_the_cpu(monkeypatch):
    def fail(*_):
        raise RuntimeError("GPU Timeout Error")

    audio = _plucks(4)
    monkeypatch.setenv("AMPHION_DEVICE", "cpu")
    expected = note_model._activations("guitar", audio)
    monkeypatch.setenv("AMPHION_DEVICE", "mlx")
    monkeypatch.setattr(note_model, "_on_apple_gpu", fail)
    np.testing.assert_array_equal(note_model._activations("guitar", audio), expected)


def test_other_code_keeps_its_pytorch_threads():
    before = torch.get_num_threads()
    note_model._workers(CPU)
    assert torch.get_num_threads() == before
    with ThreadPoolExecutor(1) as pool:  # a thread that starts later
        assert pool.submit(torch.get_num_threads).result() == before
    assert note_model._workers(CPU).submit(torch.get_num_threads).result() == 1


def test_two_first_callers_share_one_set_of_threads():
    """Guitar and bass get here together. Two sets would also leave PyTorch at one core for every thread that starts later."""
    before = torch.get_num_threads()
    for _ in range(5):
        note_model._pool.cache_clear()
        together = Barrier(2)

        def first_call(_):
            together.wait()
            return note_model._workers(CPU)

        with ThreadPoolExecutor(2) as callers:
            one, other = callers.map(first_call, range(2))
        assert one is other
        with ThreadPoolExecutor(1) as later:
            assert later.submit(torch.get_num_threads).result() == before


def test_an_nvidia_gpu_gets_one_job_at_a_time():
    assert note_model._workers(torch.device("cuda"))._max_workers == 1
    assert note_model._workers(CPU)._max_workers == note_model.WORKERS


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
