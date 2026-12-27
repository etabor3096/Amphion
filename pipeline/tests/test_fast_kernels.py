"""The fast versions of madmom's and librosa's inner loops give the same answers as the originals they replace."""
import librosa
import numpy as np
import pytest
from madmom.audio import stft as madmom_stft
from madmom.audio.signal import FramedSignal, Signal
from madmom.features.chords import CNNChordFeatureProcessor
from madmom.features.downbeats import RNNDownBeatProcessor
from madmom.features.key import CNNKeyRecognitionProcessor
from madmom.features.onsets import RNNOnsetProcessor
from madmom.ml.nn import layers

from amphion_pipeline import fast_kernels


def with_originals(monkeypatch, compute):
    with monkeypatch.context() as patch:
        patch.setattr(layers.ConvolutionalLayer, "activate", fast_kernels.original_convolution)
        patch.setattr(layers.LSTMLayer, "activate", fast_kernels.original_lstm)
        patch.setattr(layers.RecurrentLayer, "activate", fast_kernels.original_recurrent)
        patch.setattr(madmom_stft, "stft", fast_kernels.original_stft)
        patch.setattr(librosa.sequence, "_viterbi", fast_kernels.original_viterbi)
        return compute()


def test_importing_the_pipeline_installs_them():
    assert layers.ConvolutionalLayer.activate is fast_kernels.convolution
    assert layers.LSTMLayer.activate is fast_kernels.lstm
    assert layers.RecurrentLayer.activate is fast_kernels.recurrent
    assert madmom_stft.stft is fast_kernels.stft
    assert librosa.sequence._viterbi is fast_kernels.viterbi


NETWORKS = [CNNChordFeatureProcessor, CNNKeyRecognitionProcessor, RNNDownBeatProcessor, RNNOnsetProcessor]


@pytest.mark.parametrize("processor", NETWORKS)
def test_madmom_networks_give_the_same_output(processor, audio, monkeypatch):
    def compute():
        return np.asarray(processor()(Signal(audio.mono, sample_rate=audio.sample_rate)))

    np.testing.assert_allclose(compute(), with_originals(monkeypatch, compute), atol=1e-5)


@pytest.mark.parametrize("samples", [100, 5000, 44100])  # the first is shorter than one frame
@pytest.mark.parametrize("nyquist", [False, True])
def test_spectrogram_is_the_same_at_the_edges_too(samples, nyquist):
    signal = Signal(np.random.default_rng(1).uniform(-1, 1, samples).astype(np.float32), sample_rate=44100)
    frames, window = FramedSignal(signal, frame_size=2048, hop_size=441), np.hanning(2048)
    fast = fast_kernels.stft(frames, window, include_nyquist=nyquist)
    np.testing.assert_allclose(fast, fast_kernels.original_stft(frames, window, include_nyquist=nyquist), atol=1e-4)


def test_pyin_gives_exactly_the_same_pitch_track(audio, monkeypatch):
    y = librosa.resample(audio.mono, orig_sr=audio.sample_rate, target_sr=22050)

    def compute():
        return librosa.pyin(y, fmin=30.9, fmax=392.0, sr=22050, frame_length=4096, hop_length=256)

    for fast, original in zip(compute(), with_originals(monkeypatch, compute)):
        np.testing.assert_array_equal(fast, original)


@pytest.mark.parametrize("seed", range(20))
def test_viterbi_finds_the_same_path_even_with_ties(seed):
    rng = np.random.default_rng(seed)
    states = int(rng.integers(2, 30))
    log_prob = rng.integers(-4, 0, (60, states)).astype(float)  # few distinct values, so ties are common
    log_trans = rng.integers(-6, 0, (states, states)).astype(float)
    log_p_init = rng.integers(-3, 0, states).astype(float)
    path, logp = fast_kernels.viterbi(log_prob, log_trans, log_p_init)
    expected_path, expected_logp = fast_kernels.original_viterbi(log_prob, log_trans, log_p_init)
    np.testing.assert_array_equal(path, expected_path)
    np.testing.assert_array_equal(logp, expected_logp)


def test_opencv_is_never_used():
    from madmom.ml.nn import layers

    assert layers._convolve_opencv is None  # it crashes on the clip below, when it is installed


@pytest.mark.parametrize("processor", NETWORKS)
def test_very_short_audio_behaves_as_before(processor, monkeypatch):
    noise = np.random.default_rng(0).uniform(-0.5, 0.5, 22050).astype(np.float32)  # half a second

    def compute():
        return np.asarray(processor()(Signal(noise, sample_rate=44100)))

    np.testing.assert_allclose(compute(), with_originals(monkeypatch, compute), atol=1e-5)


@pytest.mark.parametrize("seed", range(10))
@pytest.mark.parametrize("melodia", [True, False])
def test_basic_pitch_finds_the_same_notes(seed, melodia):
    rng = np.random.default_rng(seed)
    # smooth in time, like real activations, and coarse, so that equal values are common
    frames = np.round(np.apply_along_axis(np.convolve, 0, rng.uniform(0, 1, (400, 88)), np.ones(15) / 15, "same"), 2)
    onsets = np.round(rng.uniform(0, 1, (400, 88)) ** 4, 2)

    def search(function):
        return function(frames.astype(np.float32), onsets.astype(np.float32), 0.5, 0.45, 11, True, 1400.0, 75.0, melodia)

    found = search(fast_kernels.note_search)
    assert found == search(fast_kernels.original_note_search)
    assert found
