"""Stage 4: chord names and the key (madmom)."""
from __future__ import annotations

import numpy as np
from madmom.audio.signal import Signal
from madmom.features.chords import CNNChordFeatureProcessor, CRFChordRecognitionProcessor
from madmom.features.key import CNNKeyRecognitionProcessor, key_prediction_to_label

CHORD_FPS = 10  # madmom's chord features and its CRF both run at 10 frames a second


def _display_name(label: str) -> str | None:
    """madmom writes "E:maj", "C#:min" and "N" (no chord). Return "E", "C#m", or None for no chord."""
    if label == "N" or ":" not in label:
        return None
    root, quality = label.split(":", 1)
    return root + ("m" if quality.startswith("min") else "")


def _logsumexp(values: np.ndarray, axis: int) -> np.ndarray:
    top = np.max(values, axis=axis, keepdims=True)
    return np.squeeze(top, axis=axis) + np.log(np.sum(np.exp(values - top), axis=axis))


def chord_posteriors(crf, features: np.ndarray) -> np.ndarray:
    """Each frame's probability of each chord class under madmom's own CRF (forward-backward): (frames, classes).

    madmom decodes only the single best path (Viterbi). The same model's marginals say how sure it was of each frame,
    without changing which chord it picks. The energy follows `madmom.ml.crf.ConditionalRandomField`: a start potential
    before the first frame, a transition into every frame, a bias and an observation term on every frame, and an end
    potential after the last.
    """
    # madmom keeps the model in float32; summing about 1800 frames of log terms needs float64 to stay normalized.
    pi, tau, bias, transition, weights = (np.asarray(x, dtype=np.float64) for x in (crf.pi, crf.tau, crf.c, crf.A, crf.W))
    emissions = bias + np.dot(np.asarray(features, dtype=np.float64), weights)  # (frames, classes)
    forward = np.empty_like(emissions)
    backward = np.empty_like(emissions)
    previous = pi
    for i in range(len(emissions)):
        forward[i] = emissions[i] + _logsumexp(previous[:, None] + transition, axis=0)
        previous = forward[i]
    backward[-1] = tau
    for i in range(len(emissions) - 2, -1, -1):
        backward[i] = _logsumexp(transition + (emissions[i + 1] + backward[i + 1])[None, :], axis=1)
    log_z = _logsumexp(forward[-1] + tau, axis=0)
    return np.exp(forward + backward - log_z)


def detect_chords(mono: np.ndarray, sample_rate: int) -> list[dict]:
    """Return chord segments in time order.

    The names and times are madmom's best path, unchanged. `confidence` is the same model's average probability, over
    the segment's frames, of the chord it named (`chord_posteriors`). What counts as low is set from the benchmark in
    `pipeline/confidence.json` (P6-01, OQ-01).
    """
    features = CNNChordFeatureProcessor()(Signal(mono, sample_rate=sample_rate))
    crf, to_labels = CRFChordRecognitionProcessor(fps=CHORD_FPS).processors
    path = crf.process(features)
    posteriors = chord_posteriors(crf, features) if len(path) else np.zeros((0, 0))
    chords = []
    for start, end, label in to_labels(path):
        name = _display_name(str(label))
        if name is not None and end > start:
            frames = np.arange(int(round(start * CHORD_FPS)), min(int(round(end * CHORD_FPS)), len(path)))
            confidence = float(np.mean(posteriors[frames, path[frames]])) if len(frames) else 0.0
            chords.append(
                {
                    "id": f"chord-{len(chords)}",
                    "startTime": round(float(start), 3),
                    "endTime": round(float(end), 3),
                    "name": name,
                    "confidence": round(min(1.0, max(0.0, confidence)), 3),
                    "edited": False,
                }
            )
    return chords


def detect_key(mono: np.ndarray, sample_rate: int) -> str | None:
    """Return the key as "E minor" or "G major", or None if it could not be found."""
    probabilities = CNNKeyRecognitionProcessor()(Signal(mono, sample_rate=sample_rate))
    return str(key_prediction_to_label(probabilities)) if probabilities.size else None
