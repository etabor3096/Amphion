import re

import numpy as np
from madmom.features.chords import CNNChordFeatureProcessor, CRFChordRecognitionProcessor
from madmom.audio.signal import Signal

from amphion_pipeline.harmony import _display_name, chord_posteriors, detect_chords, detect_key


def test_display_names_from_madmom_labels():
    assert _display_name("E:maj") == "E"
    assert _display_name("C#:min") == "C#m"
    assert _display_name("N") is None


def test_chords_are_in_time_order_inside_the_file(audio):
    chords = detect_chords(audio.mono, audio.sample_rate)
    assert chords
    for c in chords:
        assert set(c) == {"id", "startTime", "endTime", "name", "confidence", "edited"}
        assert re.fullmatch(r"[A-G][#b]?m?", c["name"]) and c["edited"] is False
        assert 0 <= c["startTime"] < c["endTime"] <= 10.05
        assert 0.0 <= c["confidence"] <= 1.0  # the model's own probability of the chord it named (P6-01)
    assert [c["startTime"] for c in chords] == sorted(c["startTime"] for c in chords)


def test_the_names_and_times_are_madmoms_own_decoding(audio):
    """The confidence is added on top: the chords themselves are exactly what madmom's recognizer returns."""
    segments = CRFChordRecognitionProcessor()(CNNChordFeatureProcessor()(Signal(audio.mono, sample_rate=audio.sample_rate)))
    expected = [(round(float(s), 3), round(float(e), 3), _display_name(str(label))) for s, e, label in segments]
    expected = [x for x in expected if x[2] is not None and x[1] > x[0]]
    got = [(c["startTime"], c["endTime"], c["name"]) for c in detect_chords(audio.mono, audio.sample_rate)]
    assert got == expected


def test_posteriors_are_probabilities_and_peak_on_the_decoded_path(audio):
    features = CNNChordFeatureProcessor()(Signal(audio.mono, sample_rate=audio.sample_rate))
    crf = CRFChordRecognitionProcessor().processors[0]
    posteriors = chord_posteriors(crf, features)
    assert posteriors.shape == (len(features), len(crf.pi))
    assert np.allclose(posteriors.sum(axis=1), 1.0, atol=1e-6)
    path = crf.process(features)
    # The best path and the per-frame most likely chord agree almost everywhere.
    assert np.mean(posteriors.argmax(axis=1) == path) > 0.8


def test_key_is_a_name_or_none(audio):
    key = detect_key(audio.mono, audio.sample_rate)
    assert key is None or re.fullmatch(r"[A-G][#b]? (major|minor)", key)
