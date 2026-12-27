"""The tuning the user gives (#225): the open strings of the guitar and the bass, checked before anything uses them.

A tuning is a tuple of MIDI pitches, string 1 (the highest) first, like `OPEN_STRING_PITCHES`. An instrument that is left out is in
standard tuning. The pipeline never guesses a tuning from the audio: a tuning and a lower key can sound the same (OQ-05).
"""
from __future__ import annotations

import librosa

from .tab_weights import OPEN_STRING_PITCHES

LOWEST_PITCH = {"guitar": 28, "bass": 23}  # E1 and B0: the bass note finder listens no lower than B0 (`bass_notes.LOWEST`)
MAX_CHANGE = 12  # semitones a string may be from its standard pitch: past an octave it is a mistake, not a tuning


def check_open_strings(open_strings: dict | None) -> dict[str, tuple[int, ...]]:
    """Every instrument's open strings, standard where none are given. Raises ValueError on anything that is not a tuning."""
    checked = dict(OPEN_STRING_PITCHES)
    for instrument, pitches in (open_strings or {}).items():
        if instrument not in checked:
            raise ValueError(f"no such instrument: {instrument!r}")
        standard = OPEN_STRING_PITCHES[instrument]
        if not isinstance(pitches, (list, tuple)) or len(pitches) != len(standard):
            raise ValueError(f"a {instrument} tuning needs {len(standard)} strings")
        for string, (pitch, usual) in enumerate(zip(pitches, standard), start=1):
            if type(pitch) is not int or abs(pitch - usual) > MAX_CHANGE or pitch < LOWEST_PITCH[instrument]:
                raise ValueError(f"{instrument} string {string} can't be tuned to {pitch!r}")
        checked[instrument] = tuple(pitches)
    return checked


def parse_tuning(text: str) -> tuple[int, ...]:
    """Note names, thickest string first as players say them ("D2 A2 D3 G3 B3 E4"), as pitches with string 1 first."""
    if not text.split():
        raise ValueError("no strings given")
    try:
        return tuple(int(librosa.note_to_midi(name)) for name in reversed(text.split()))
    except librosa.util.exceptions.ParameterError as error:
        raise ValueError(f"not a list of note names: {text!r}") from error
