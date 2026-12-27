"""Faster versions of three slow inner loops in madmom and librosa. The math is the same, so the tabs are the same.

Profiling a 3-minute song showed most of the time outside Demucs going to three loops, none of which used the hardware:

* madmom's convolution (chords, key). madmom uses OpenCV when it is installed and otherwise falls back, silently, to
  `scipy.ndimage.convolve`, one channel and filter at a time on one core. Here PyTorch, already in the stack, does it.
* madmom's LSTM (beats, downbeats), a Python-level loop over every frame. Here Numba compiles it.
* librosa's Viterbi search (pYIN, the bass). It tries every jump between about 900 pitch states in every frame, although
  pYIN only allows short ones. Here the short jumps are searched one by one and all the others, which share one tiny
  probability, as a group. The path is exactly the same.

`install()` puts them in place. It changes library internals, which is safe only because the versions are pinned
(`requirements.txt`); `tests/test_fast_kernels.py` checks each one against the original it replaces.
"""
from __future__ import annotations

import librosa.sequence
import numba
import numpy as np
import torch
from madmom.ml.nn import activations, layers

original_convolution = layers.ConvolutionalLayer.activate
original_lstm = layers.LSTMLayer.activate
original_viterbi = librosa.sequence._viterbi


def convolution(self, data, **kwargs):
    """`ConvolutionalLayer.activate`, with PyTorch."""
    if data.ndim == 2:
        data = data[:, :, None]
    if self.pad not in ("valid", "same") or data.shape[2] != self.weights.shape[0]:
        return original_convolution(self, data, **kwargs)  # raises madmom's own error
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


def install() -> None:
    """Use the fast versions from now on, in this process. Calling it again changes nothing."""
    layers.ConvolutionalLayer.activate = convolution
    layers.LSTMLayer.activate = lstm
    librosa.sequence._viterbi = viterbi
