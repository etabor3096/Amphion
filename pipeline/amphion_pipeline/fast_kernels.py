"""Faster versions of a few slow inner loops in madmom, librosa and Basic Pitch. The math is the same, so the tabs are the same.

Profiling a 3-minute song showed most of the time outside Demucs going to these loops, none of which used the hardware:

* madmom's convolution (chords, key). madmom uses OpenCV when it is installed and otherwise falls back, silently, to
  `scipy.ndimage.convolve`, one channel and filter at a time on one core. Here PyTorch, already in the stack, does it.
* madmom's recurrent layers (LSTM for beats, plain for onsets), a Python-level loop over every frame. Here Numba compiles it.
* madmom's spectrogram (beats, onsets), one FFT call per frame. Here many frames go into each call.
* librosa's Viterbi search (pYIN, the bass). It tries every jump between about 900 pitch states in every frame, although
  pYIN only allows short ones. Here the short jumps are searched one by one and all the others, which share one tiny
  probability, as a group. The path is exactly the same.
* Basic Pitch's note search, which looked through the whole song for its loudest remaining frame once per note. Here the
  loudest value of each frame is remembered, and only the frames that changed are looked at again.

`install()` puts them in place. It changes library internals, which is safe only because the versions are pinned
(`requirements.txt`); `tests/test_fast_kernels.py` checks each one against the original it replaces.
"""
from __future__ import annotations

import librosa.sequence
import numba
import numpy as np
import scipy.fft
import torch
from basic_pitch import note_creation
from madmom.audio import stft as madmom_stft
from madmom.audio.signal import FramedSignal
from madmom.ml.nn import activations, layers

original_convolution = layers.ConvolutionalLayer.activate
original_lstm = layers.LSTMLayer.activate
original_recurrent = layers.RecurrentLayer.activate
original_stft = madmom_stft.stft
original_viterbi = librosa.sequence._viterbi
original_note_search = note_creation.output_to_notes_polyphonic


def convolution(self, data, **kwargs):
    """`ConvolutionalLayer.activate`, with PyTorch."""
    if data.ndim == 2:
        data = data[:, :, None]
    smaller = data.shape[0] < self.weights.shape[2] or data.shape[1] < self.weights.shape[3]  # audio under about 2 seconds
    if smaller or self.pad not in ("valid", "same") or data.shape[2] != self.weights.shape[0]:
        return original_convolution(self, data, **kwargs)  # PyTorch refuses an input smaller than the filter
    # madmom convolves (kernel flipped); PyTorch correlates. (in, out, time, freq) -> (out, in, time, freq)
    # np.array copies: a flipped 1x1 kernel already counts as contiguous, but keeps a negative stride PyTorch refuses.
    kernels = np.array(self.weights[:, :, ::-1, ::-1].transpose(1, 0, 2, 3), dtype=np.float32, order="C")
    frames = np.array(data.transpose(2, 0, 1)[None], dtype=np.float32, order="C")
    with torch.inference_mode():
        result = torch.nn.functional.conv2d(torch.from_numpy(frames), torch.from_numpy(kernels), padding=self.pad)
    out = np.asfortranarray(result[0].numpy().transpose(1, 2, 0))
    out += self.bias
    if self.activation_fn is not None:
        self.activation_fn(out, out=out)
    if self.stride not in (None, 1, (1, 1)):
        out = out[:: self.stride[0], :: self.stride[1]]
    return out


@numba.njit(nogil=True)
def _lstm_loop(inputs, recurrent, peepholes, previous, state):
    """`inputs`, `recurrent`, `peepholes`: input gate, forget gate, cell, output gate, in that order."""
    frames, hidden = inputs.shape[1], inputs.shape[2]
    one = np.float32(1.0)
    out = np.empty((frames, hidden), dtype=np.float32)
    previous, state = previous.copy(), state.copy()
    total = np.empty((4, hidden), dtype=np.float32)
    for t in range(frames):
        for g in range(4):
            for h in range(hidden):
                total[g, h] = inputs[g, t, h]
            for k in range(hidden):  # row by row, so the compiler can vectorize it without reordering any sum
                p = previous[k]
                for h in range(hidden):
                    total[g, h] += p * recurrent[g, k, h]
        for h in range(hidden):
            input_gate = one / (one + np.exp(-(total[0, h] + state[h] * peepholes[0, h])))
            forget_gate = one / (one + np.exp(-(total[1, h] + state[h] * peepholes[1, h])))
            state[h] = np.tanh(total[2, h]) * input_gate + state[h] * forget_gate
            output_gate = one / (one + np.exp(-(total[3, h] + state[h] * peepholes[3, h])))
            previous[h] = np.tanh(state[h]) * output_gate
            out[t, h] = previous[h]
    return out, previous, state


def lstm(self, data, reset=True):
    """`LSTMLayer.activate`, compiled. Falls back to madmom for a layer with unusual activation functions."""
    gates = (self.input_gate, self.forget_gate, self.cell, self.output_gate)
    usual = (activations.sigmoid, activations.sigmoid, activations.tanh, activations.sigmoid)
    if self.activation_fn is not activations.tanh or any(g.activation_fn is not fn for g, fn in zip(gates, usual)):
        return original_lstm(self, data, reset=reset)
    if reset:
        self.reset()
    hidden = self.cell.bias.size
    nothing = np.zeros(hidden, dtype=np.float32)
    data = np.asarray(data, dtype=np.float32)
    out, self._prev, self._state = _lstm_loop(
        np.stack([np.dot(data, g.weights) + g.bias for g in gates]).astype(np.float32),
        np.stack([g.recurrent_weights for g in gates]).astype(np.float32),
        np.stack([nothing if g.peephole_weights is None else g.peephole_weights for g in gates]).astype(np.float32),
        np.asarray(self._prev, dtype=np.float32),
        np.asarray(self._state, dtype=np.float32),
    )
    return out


@numba.njit(nogil=True)
def _recurrent_loop(out, recurrent, previous):
    frames, hidden = out.shape
    previous = previous.copy()
    for t in range(frames):
        for k in range(hidden):
            p = previous[k]
            for h in range(hidden):
                out[t, h] += p * recurrent[k, h]
        for h in range(hidden):
            out[t, h] = np.tanh(out[t, h])
        previous[:] = out[t]


def recurrent(self, data, reset=True):
    """`RecurrentLayer.activate`, compiled. Falls back to madmom for an activation function other than tanh."""
    if self.activation_fn is not activations.tanh:
        return original_recurrent(self, data, reset=reset)
    if reset:
        self.reset()
    out = np.array(np.dot(data, self.weights) + self.bias, dtype=np.float32, order="C")
    if len(out):
        _recurrent_loop(out, np.array(self.recurrent_weights, dtype=np.float32), np.array(self._prev, dtype=np.float32))
        self._prev = out[-1]
    return out


_FRAMES_PER_FFT = 256  # few enough to stay in the processor's cache


def stft(frames, window, fft_size=None, circular_shift=False, include_nyquist=False, fftw=None):
    """`madmom.audio.stft.stft`, many frames per FFT call. Falls back to madmom for the options the pipeline does not use."""
    plain = isinstance(frames, FramedSignal) and frames.ndim == 2 and np.ndim(frames.signal) == 1 and window is not None
    if not plain or circular_shift or fftw or fft_size not in (None, frames.frame_size):
        return original_stft(frames, window, fft_size, circular_shift, include_nyquist, fftw)
    size, count = int(frames.frame_size), len(frames)
    bins = (size >> 1) + bool(include_nyquist)
    # the same frame positions as madmom.audio.signal.signal_frame, with silence outside the signal
    starts = (np.arange(count) * frames.hop_size).astype(int) - size // 2 - int(frames.origin)
    signal = np.asarray(frames.signal)
    before = max(0, -int(starts.min(initial=0)))
    after = max(0, int(starts.max(initial=0)) + size - len(signal))
    windows = np.lib.stride_tricks.sliding_window_view(np.pad(signal, (before, after)), size)
    data = np.empty((count, bins), madmom_stft.STFT_DTYPE)
    for i in range(0, count, _FRAMES_PER_FFT):
        chunk = np.multiply(windows[starts[i : i + _FRAMES_PER_FFT] + before], window)
        data[i : i + _FRAMES_PER_FFT] = scipy.fft.rfft(chunk, axis=1)[:, :bins]
    return data


@numba.njit(nogil=True)
def _viterbi_loop(log_prob, starts, sources, weights, floor, log_p_init):
    steps, states = log_prob.shape
    value = log_prob[0] + log_p_init
    pointers = np.empty((steps, states), dtype=np.uint16)
    following = np.empty(states, dtype=np.float64)
    for t in range(1, steps):
        top = 0
        for k in range(1, states):
            if value[k] > value[top]:
                top = k
        jump = value[top] + floor  # the best of all the jumps that share the floor probability
        for j in range(states):
            best, where = jump, top
            for i in range(starts[j], starts[j + 1]):
                score = value[sources[i]] + weights[i]
                if score > best or (score == best and sources[i] < where):  # the lowest state wins a tie, as in argmax
                    best, where = score, sources[i]
            pointers[t, j] = where
            following[j] = log_prob[t, j] + best
        value, following = following, value
    path = np.empty(steps, dtype=np.uint16)
    path[-1] = np.argmax(value)
    for t in range(steps - 2, -1, -1):
        path[t] = pointers[t + 1, path[t + 1]]
    return path, value[path[-1]]


def viterbi(log_prob, log_trans, log_p_init):
    """`librosa.sequence._viterbi`: (steps, states) log probabilities to (best path, its log probability)."""
    floor = log_trans.min()
    into, sources = np.nonzero(log_trans.T > floor)  # grouped by the state each jump goes into
    starts = np.searchsorted(into, np.arange(log_trans.shape[0] + 1))
    path, logp = _viterbi_loop(
        np.ascontiguousarray(log_prob, dtype=np.float64), starts, sources,
        log_trans[sources, into].astype(np.float64), float(floor), np.asarray(log_p_init, dtype=np.float64),
    )
    return path, np.array([logp])


@numba.njit(nogil=True)
def _clear(energy, frame, pitch):
    """Use up one frame of a note, and its neighbors a semitone away, so no other note is found there."""
    energy[frame, pitch] = 0
    if pitch < 87:  # basic_pitch.note_creation.MAX_FREQ_IDX
        energy[frame, pitch + 1] = 0
    if pitch > 0:
        energy[frame, pitch - 1] = 0


@numba.njit(nogil=True)
def _note_search_loop(energy, onset_frames, onset_pitches, threshold, shortest, melodia, tolerance):
    """(first frame, end frame, pitch) of each note, in the order Basic Pitch finds them. Uses up `energy`."""
    frames, pitches = energy.shape
    found = []
    for start, pitch in zip(onset_frames, onset_pitches):
        if start >= frames - 1:
            continue
        i, quiet = start + 1, 0
        while i < frames - 1 and quiet < tolerance:
            quiet = quiet + 1 if energy[i, pitch] < threshold else 0
            i += 1
        i -= quiet
        if i - start <= shortest:
            continue
        for j in range(start, i):
            _clear(energy, j, pitch)
        found.append((start, i, pitch))
    if not melodia:
        return found
    loudest = np.empty(frames, dtype=energy.dtype)
    for i in range(frames):
        loudest[i] = energy[i].max()
    while True:
        middle = np.argmax(loudest)  # the first of equals, like np.argmax over the whole matrix
        if not loudest[middle] > threshold:
            return found
        pitch = np.argmax(energy[middle])
        energy[middle, pitch] = 0
        i, quiet = middle + 1, 0
        while i < frames - 1 and quiet < tolerance:
            quiet = quiet + 1 if energy[i, pitch] < threshold else 0
            _clear(energy, i, pitch)
            i += 1
        last, end = i, i - 1 - quiet
        i, quiet = middle - 1, 0
        while i > 0 and quiet < tolerance:
            quiet = quiet + 1 if energy[i, pitch] < threshold else 0
            _clear(energy, i, pitch)
            i -= 1
        start = i + 1 + quiet
        for j in range(max(i, 0), min(last + 1, frames)):
            loudest[j] = energy[j].max()
        if end - start > shortest:
            found.append((start, end, pitch))


def note_search(frames, onsets, onset_thresh, frame_thresh, min_note_len, infer_onsets, max_freq, min_freq,
                melodia_trick=True, energy_tol=11):
    """`basic_pitch.note_creation.output_to_notes_polyphonic`, compiled. The preparation is Basic Pitch's own."""
    onsets, frames = note_creation.constrain_frequency(onsets, frames, max_freq, min_freq)
    if infer_onsets:
        onsets = note_creation.get_infered_onsets(onsets, frames)
    peaks = np.zeros(onsets.shape)
    at = note_creation.scipy.signal.argrelmax(onsets, axis=0)
    peaks[at] = onsets[at]
    onset_frames, onset_pitches = np.where(peaks >= onset_thresh)
    found = _note_search_loop(
        np.array(frames, dtype=np.float64), onset_frames[::-1].copy(), onset_pitches[::-1].copy(),
        float(frame_thresh), int(min_note_len), bool(melodia_trick), int(energy_tol),
    )
    return [(a, b, p + note_creation.MIDI_OFFSET, np.mean(frames[a:b, p])) for a, b, p in found]


def install() -> None:
    """Use the fast versions from now on, in this process. Calling it again changes nothing."""
    layers.ConvolutionalLayer.activate = convolution
    # `convolution` hands clips under about 2 seconds back to madmom, whose OpenCV path crashes on them. Its SciPy path does not, so
    # the result is the same whether OpenCV is installed or not.
    layers._convolve_opencv = None
    layers.LSTMLayer.activate = lstm
    layers.RecurrentLayer.activate = recurrent
    madmom_stft.stft = stft
    librosa.sequence._viterbi = viterbi
    note_creation.output_to_notes_polyphonic = note_search
