"""A recording of a bass alone skips the separated parts for its notes; anything else must not (separate.py)."""
import numpy as np
import pytest

from amphion_pipeline.separate import is_bass_alone

SR = 44100
T = np.arange(SR * 2) / SR


def _tones(*pairs):
    return sum(level * np.sin(2 * np.pi * freq * T) for freq, level in pairs)


BASS = _tones((55, 0.2), (110, 0.8), (165, 0.4))  # a weak fundamental under strong harmonics, like a phone recording
SILENT = np.zeros_like(T)


def test_a_bass_with_nothing_else_is_bass_alone():
    assert is_bass_alone(BASS, SR, SILENT)


def test_higher_notes_beside_the_bass_are_not_bass_alone():
    assert not is_bass_alone(BASS + _tones((660, 0.2)), SR, SILENT)


def test_a_dull_recording_with_other_instruments_is_not_bass_alone():
    assert not is_bass_alone(BASS, SR, 0.3 * BASS)  # little high energy, but the drums or vocals parts hold sound


def test_silence_is_not_bass_alone():
    assert not is_bass_alone(SILENT, SR, SILENT)


@pytest.mark.parametrize("bass_alone", [True, False])
def test_separate_parts_writes_the_recording_as_the_bass_only_when_it_is_alone(bass_alone, audio, tmp_path, monkeypatch):
    import soundfile as sf

    from amphion_pipeline import separate

    monkeypatch.setattr(separate, "is_bass_alone", lambda *_: bass_alone)
    paths, harmonic = separate.separate_parts(audio.stereo, audio.sample_rate, tmp_path)
    assert set(paths) == ({"bass"} if bass_alone else {"guitar", "bass"})
    assert sorted(p.name for p in tmp_path.iterdir()) == sorted(p.name for p in paths.values())  # nothing else (RC-03)
    written = sf.read(paths["bass"], dtype="float32")[0].T
    assert np.allclose(written, audio.stereo, atol=1e-3) == bass_alone
    assert harmonic.shape == audio.mono.shape


def test_a_bass_alone_result_has_no_guitar_part(clip_path, monkeypatch):
    from amphion_pipeline import analyze, separate

    monkeypatch.setattr(separate, "is_bass_alone", lambda *_: True)
    document = analyze(clip_path)
    assert document["guitar"] is None and document["bass"] is not None
