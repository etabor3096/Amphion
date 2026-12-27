"""The attack alignment of tools/make_reference/align.py, on generated clicks."""
import sys
from pathlib import Path

import numpy as np
import pytest
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools" / "make_reference"))

import align  # noqa: E402

ATTACKS = np.array([0.5, 1.1, 1.45, 2.2, 2.75, 3.3, 3.62, 4.4])


@pytest.fixture(scope="module")
def env(tmp_path_factory):
    """Eight decaying 110 Hz plucks at uneven times, so no other shift lines them all up."""
    t = np.arange(5 * align.SR) / align.SR
    audio = sum(np.where(t >= a, np.sin(2 * np.pi * 110 * (t - a) + 1) * np.exp(-8 * np.maximum(t - a, 0)), 0) for a in ATTACKS)
    path = tmp_path_factory.mktemp("audio") / "plucks.wav"
    sf.write(path, 0.3 * audio, align.SR)
    return align.attack_env(str(path))


@pytest.mark.parametrize("error", [-0.05, 0.0, 0.04])
def test_attack_shift_undoes_a_small_timing_error(env, error):
    assert align.attack_shift(env, ATTACKS + error) == pytest.approx(-error, abs=0.01)


def test_attack_shift_stays_within_its_reach(env):
    assert abs(align.attack_shift(env, ATTACKS + 0.3, reach=0.08)) <= 0.08
