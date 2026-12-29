"""Stage 2: find the notes in a separated guitar or bass part with a model trained for that instrument.

The network is the high-resolution transcription CRNN of Kong et al. (arXiv:2010.01815): from a log-mel spectrogram it
predicts, 100 times a second and for each of 88 pitches, whether a note is starting, ending and sounding, and how hard it was
played. Around a note's start its onset output rises and falls in a straight line, so the start is read to better than one frame.
Riley et al. trained it for guitar (arXiv:2402.15258, arXiv:2408.08653) and bass and published the weights
(https://huggingface.co/xavriley/midi-transcription-models, tagged MIT). This is a small inference-only version of their code
(https://github.com/xavriley/piano_transcription_inference): it gives nearly the same notes, faster (see _activations) and without
its extra dependencies.
"""
from __future__ import annotations

import logging
import os
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
from pathlib import Path
from threading import Barrier, Lock

import librosa
import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F
from huggingface_hub import hf_hub_download
from torch.nn.utils.fusion import fuse_conv_bn_eval

from .separate import pick_device

log = logging.getLogger("amphion_pipeline")

REPO = "xavriley/midi-transcription-models"
REVISION = "b7bec65a2b860aca72856b0feef58b5df407b777"  # pinned: the files cannot change under us
WEIGHTS = {"guitar": "guitar-gaps.pth", "bass": "filobass_20000_iterations.pth"}
# The notes each instrument can play in standard tuning, as MIDI: the open low string to the 24th fret of the top string.
PITCH_RANGE = {"guitar": (40, 88), "bass": (28, 67)}

SAMPLE_RATE = 16000
HOP = 160  # 100 frames a second
FFT = 2048
FRAMES_PER_SECOND = SAMPLE_RATE // HOP
SEGMENT = 10 * SAMPLE_RATE  # the length the model was trained on
CONTEXT = 8  # frames: eight 3-wide convolutions, one frame each side per convolution
WORKERS = min(8, os.cpu_count() or 1)  # threads of one core each: four networks for the guitar and four for the bass
BATCH = 16  # pieces the recurrent layers take at a time; more is hardly faster and needs more memory
LOWEST_PITCH = 21  # the first of the 88 outputs is A0
ONSET_THRESHOLD = OFFSET_THRESHOLD = 0.3  # the authors' defaults, not tuned on the benchmark
FRAME_THRESHOLD = 0.1
LONGEST_NOTE = 6 * FRAMES_PER_SECOND
NORM_EPS = 0.01  # the value the weights were trained with, not PyTorch's default


class _ConvBlock(nn.Module):
    def __init__(self, inputs: int, outputs: int):
        super().__init__()
        self.conv1 = nn.Conv2d(inputs, outputs, 3, padding=1, bias=False)
        self.conv2 = nn.Conv2d(outputs, outputs, 3, padding=1, bias=False)
        self.bn1 = nn.BatchNorm2d(outputs, eps=NORM_EPS)
        self.bn2 = nn.BatchNorm2d(outputs, eps=NORM_EPS)

    def fuse(self):
        """Fold each normalization into the convolution before it: the same numbers in one step less."""
        self.conv1, self.bn1 = fuse_conv_bn_eval(self.conv1, self.bn1), nn.Identity()
        self.conv2, self.bn2 = fuse_conv_bn_eval(self.conv2, self.bn2), nn.Identity()

    def forward(self, x):
        x = F.relu_(self.bn1(self.conv1(x)))
        return F.avg_pool2d(F.relu_(self.bn2(self.conv2(x))), (1, 2))


class _AcousticModel(nn.Module):
    def __init__(self):
        super().__init__()
        self.conv_block1 = _ConvBlock(1, 48)
        self.conv_block2 = _ConvBlock(48, 64)
        self.conv_block3 = _ConvBlock(64, 96)
        self.conv_block4 = _ConvBlock(96, 128)
        self.fc5 = nn.Linear(1792, 768, bias=False)
        self.bn5 = nn.BatchNorm1d(768)
        self.gru = nn.GRU(768, 256, num_layers=2, batch_first=True, bidirectional=True)
        self.fc = nn.Linear(512, 88)

    def blocks(self):
        return self.conv_block1, self.conv_block2, self.conv_block3, self.conv_block4

    def convolutions(self, x):
        """Most of the work. Each frame depends only on the CONTEXT frames either side of it."""
        for block in self.blocks():
            x = block(x)
        return x.transpose(1, 2).flatten(2)

    def features(self, x, convolutions=None):
        x = self.fc5((convolutions or self.convolutions)(x))
        return F.relu(self.bn5(x.transpose(1, 2)).transpose(1, 2))

    def forward(self, features):
        return torch.sigmoid(self.fc(self.gru(features)[0]))


class _Transcriber(nn.Module):
    """The attribute names are the checkpoint's, so its weights load with every name checked."""

    def __init__(self):
        super().__init__()
        self.register_buffer("mel", torch.zeros(FFT // 2 + 1, 229))
        self.register_buffer("window", torch.hann_window(FFT))
        self.bn0 = nn.BatchNorm2d(229, eps=NORM_EPS)
        self.frame_model = _AcousticModel()
        self.reg_onset_model = _AcousticModel()
        self.reg_offset_model = _AcousticModel()
        self.velocity_model = _AcousticModel()
        self.reg_onset_gru = nn.GRU(88 * 2, 256, batch_first=True, bidirectional=True)
        self.reg_onset_fc = nn.Linear(512, 88)
        self.frame_gru = nn.GRU(88 * 3, 256, batch_first=True, bidirectional=True)
        self.frame_fc = nn.Linear(512, 88)

    def spectrogram(self, audio):
        """(samples,) to (1, 1, frames, 229)."""
        spectrum = torch.stft(audio[None], FFT, HOP, window=self.window, center=True, pad_mode="reflect", return_complex=True)
        x = (spectrum.real**2 + spectrum.imag**2).transpose(1, 2) @ self.mel
        x = 10.0 * torch.log10(x.clamp(min=1e-10))
        return self.bn0(x[:, None].transpose(1, 3)).transpose(1, 3)

    def acoustic_models(self):
        return self.frame_model, self.reg_onset_model, self.reg_offset_model, self.velocity_model

    def onsets(self, onset, velocity):
        return torch.sigmoid(self.reg_onset_fc(self.reg_onset_gru(torch.cat((onset, onset**0.5 * velocity), dim=2))[0]))

    def frames(self, frame, onset, offset):
        return torch.sigmoid(self.frame_fc(self.frame_gru(torch.cat((frame, onset, offset), dim=2))[0]))


def weights_path(instrument: str) -> str:
    """The instrument's checkpoint (about 100 MB): downloaded once, then read from the Hugging Face cache."""
    return hf_hub_download(REPO, WEIGHTS[instrument], revision=REVISION)


_LOADING = Lock()  # PyTorch's list of allowed types is shared by all threads, and the two instruments load at the same time


def _load_weights(path: str) -> dict:
    """The checkpoint's tensors. weights_only: a checkpoint is a pickle, which could otherwise run code. The files also hold a
    few NumPy arrays (training statistics, unused here), so exactly the types those need are allowed."""
    from numpy._core.multiarray import _reconstruct

    allowed = [(_reconstruct, "numpy.core.multiarray._reconstruct"), np.ndarray, np.dtype, *{type(np.dtype(t)) for t in ("f4", "f8", "i8")}]
    with _LOADING, torch.serialization.safe_globals(allowed):
        return torch.load(path, map_location="cpu", weights_only=True)["model"]


@lru_cache(maxsize=len(WEIGHTS))
def _model(instrument: str) -> _Transcriber:
    weights = _load_weights(weights_path(instrument))
    mel = weights["logmel_extractor.melW"]
    weights = {name: value for name, value in weights.items() if not name.startswith(("spectrogram_extractor.", "logmel_extractor."))}
    model = _Transcriber()
    model.load_state_dict({**weights, "mel": mel, "window": model.window})
    model.eval()
    for network in model.acoustic_models():
        for block in network.blocks():
            block.fuse()
    return model.to(memory_format=torch.channels_last)  # the faster layout for the convolutions


_GPU = Lock()  # one instrument at a time: guitar and bass running on an Apple GPU together could hang


@lru_cache(maxsize=len(WEIGHTS))
def _gpu_convolutions(instrument: str) -> list:
    from .note_model_mlx import Convolutions  # Apple only

    return [Convolutions(network.blocks()) for network in _model(instrument).acoustic_models()]


def _on_apple_gpu(instrument: str, spectrogram: torch.Tensor) -> list[torch.Tensor]:
    from .note_model_mlx import free_memory  # Apple only

    networks = _model(instrument).acoustic_models()
    try:
        return [_halves(network, spectrogram, gpu) for network, gpu in zip(networks, _gpu_convolutions(instrument))]
    finally:
        free_memory()


def _halves(network: _AcousticModel, spectrogram: torch.Tensor, convolutions=None) -> torch.Tensor:
    """What the recurrent layers read, for the whole part: (halves of a piece, frames, 768)."""
    frames = SEGMENT // 2 // HOP
    found = []
    with torch.inference_mode():  # it is set per thread
        for start in range(0, spectrogram.shape[2] - 1, frames):
            first = max(0, start - CONTEXT)
            piece = network.features(spectrogram[:, :, first : start + frames + CONTEXT], convolutions)
            found.append(piece[0, start - first :][:frames])
        return torch.stack(found)


def _features(instrument: str, spectrogram: torch.Tensor) -> list[torch.Tensor]:
    """`_halves` of each of the four networks, with the convolutions on the GPU of a Mac. The recurrent layers stay on the CPU, because
    an Apple GPU is slower at those."""
    if pick_device() == "mlx":
        try:
            with _GPU:
                return _on_apple_gpu(instrument, spectrogram)
        except RuntimeError as error:
            log.warning("the GPU failed, finding the notes on the CPU instead: %s", error)
    spectrogram = spectrogram.contiguous(memory_format=torch.channels_last)
    return list(_workers(spectrogram.device).map(lambda network: _halves(network, spectrogram), _model(instrument).acoustic_models()))


_STARTING = Lock()  # guitar and bass ask for the threads at the same time, and `lru_cache` alone would let both start a set


def _workers(device: torch.device) -> ThreadPoolExecutor:
    """The threads to work on: WORKERS of them for the CPU, and one for an NVIDIA GPU, so that it has one job at a time."""
    with _STARTING:
        return _pool(WORKERS if device.type == "cpu" else 1)


@lru_cache(maxsize=2)
def _pool(threads: int) -> ThreadPoolExecutor:
    """Threads that each use one core. PyTorch would otherwise split every small step over all cores, and the guitar and the bass,
    which run at the same time, would fight for them."""
    usual = torch.get_num_threads()
    all_started = Barrier(threads)

    def one_core():
        torch.get_num_threads()  # a thread's first use of PyTorch takes the default, which would undo a limit set before it
        torch.set_num_threads(1)

    pool = ThreadPoolExecutor(threads, "note-model", initializer=one_core)
    list(pool.map(lambda _: all_started.wait(), range(threads)))
    torch.set_num_threads(usual)  # the call above also changes the default for threads that start later
    return pool


def _activations(instrument: str, audio: np.ndarray) -> np.ndarray:
    """(3, frames, 88), onset, offset and frame, for the whole part. It is read in 10-second pieces that overlap by half; each piece
    gives its middle. Two pieces share each half, so its convolutions are computed once and used in both. The recurrent layers take many
    pieces at a time, which gives the same numbers to within rounding, in less time."""
    half = SEGMENT // 2
    pieces = max(1, 2 * int(np.ceil(len(audio) / SEGMENT)) - 1)
    padded = np.zeros((pieces + 1) * half, dtype=np.float32)
    padded[: len(audio)] = audio
    quarter = half // HOP // 2
    device = "cuda" if pick_device() == "cuda" else "cpu"  # an NVIDIA GPU does all of it; `_features` has the part a Mac's GPU does
    model = _model(instrument).to(device)
    with torch.inference_mode():
        features = _features(instrument, model.spectrogram(torch.from_numpy(padded).to(device)))

    def batches(network, *inputs) -> list:
        """`network` on every piece, as jobs that each take BATCH pieces."""
        def job(i):
            with torch.inference_mode():
                return network(*(x[i : i + BATCH] for x in inputs))
        return [_workers(inputs[0].device).submit(job, i) for i in range(0, pieces, BATCH)]

    def joined(jobs) -> torch.Tensor:
        return torch.cat([job.result() for job in jobs])

    def in_pieces(network):
        return lambda first, second: network(torch.cat((first, second), dim=1))

    acoustic = [batches(in_pieces(network), x[:-1], x[1:]) for network, x in zip(model.acoustic_models(), features)]
    frame, onset, offset, velocity = (joined(jobs) for jobs in acoustic)
    onset = joined(batches(model.onsets, onset, velocity))
    frame = joined(batches(model.frames, frame, onset, offset))
    found = torch.stack((onset, offset, frame)).cpu().numpy()  # (3, pieces, frames of a piece, 88)
    middles = found[:, :, quarter : 3 * quarter].reshape(3, -1, found.shape[-1])
    return np.concatenate((found[:, 0, :quarter], middles, found[:, -1, 3 * quarter :]), axis=1)


def _peaks(x: np.ndarray, threshold: float, reach: int) -> tuple[np.ndarray, np.ndarray]:
    """Where x (frames,) peaks above the threshold, rising and falling for `reach` frames each side, and how far (in frames)
    the true peak is from that frame (Kong et al., section III-D)."""
    peak = x > threshold
    peak[:reach] = peak[len(x) - reach :] = False
    for i in range(reach):
        peak[reach:-reach] &= x[reach - i : len(x) - reach - i] >= x[reach - i - 1 : len(x) - reach - i - 1]
        peak[reach:-reach] &= x[reach + i : len(x) - reach + i] >= x[reach + i + 1 : len(x) - reach + i + 1 or None]
    shift = np.zeros(len(x))
    for n in np.flatnonzero(peak):
        before, here, after = x[n - 1], x[n], x[n + 1]
        lower = min(before, after)
        shift[n] = (after - before) / (here - lower) / 2 if here > lower else 0.0
    return peak, shift


def _notes_of_pitch(onset, offset, frame) -> list[tuple[float, float, float]]:
    """(start, end, onset output at the start) of one pitch's notes, in frames. A note ends when its frames fade, or at its predicted end if that
    comes well before, or where the pitch is struck again."""
    starts, start_shift = _peaks(onset, ONSET_THRESHOLD, 2)
    ends, end_shift = _peaks(offset, OFFSET_THRESHOLD, 4)
    begins = np.flatnonzero(starts)
    notes = []
    for i, begin in enumerate(begins):
        following = begins[i + 1] if i + 1 < len(begins) else len(onset)
        last = min(following - 1, begin + LONGEST_NOTE)
        faded = np.flatnonzero(frame[begin + 1 : last + 1] <= FRAME_THRESHOLD)
        if len(faded):
            end = begin + 1 + int(faded[0])
            released = np.flatnonzero(ends[begin + 1 : end + 1])
            if len(released) and 2 * (begin + 1 + int(released[0])) > end + begin:
                end = begin + 1 + int(released[0])
            finish = end + end_shift[end]
        else:
            finish = last + (0.0 if following < len(onset) and last == following - 1 else end_shift[last])
        notes.append((begin + start_shift[begin], finish, float(onset[begin])))
    return notes


def transcribe(audio: np.ndarray, instrument: str) -> list[dict]:
    """The notes in mono 16 kHz audio, in time order. string and fret are null until the tab-assignment step (P1-05).

    `confidence` is the model's onset output at the note's start, 0.3 to 1: how sure it is that a note starts there. Its velocity
    output is not used: on the benchmark it is 0.7 to 0.8 for nearly every note, right or wrong.
    """
    onset, offset, frame = _activations(instrument, audio)
    low, high = PITCH_RANGE[instrument]
    length = len(audio) / SAMPLE_RATE  # the last piece is padded with silence, where a note can seem to ring on
    found = []
    for pitch in range(low, high + 1):
        k = pitch - LOWEST_PITCH
        for start, end, sure in _notes_of_pitch(onset[:, k], offset[:, k], frame[:, k]):
            start, end = max(0.0, start / FRAMES_PER_SECOND), end / FRAMES_PER_SECOND
            if start < length:
                found.append((start, pitch, max(0.01, min(end, length) - start), sure))
    return [
        {
            "id": f"{instrument}-{index}",
            "startTime": round(float(start), 3),
            "duration": round(float(duration), 3),
            "string": None,
            "fret": None,
            "pitch": pitch,
            "confidence": round(min(1.0, max(0.0, sure)), 3),
            "edited": False,
        }
        for index, (start, pitch, duration, sure) in enumerate(sorted(found))
    ]


def transcribe_file(path: Path, instrument: str) -> list[dict]:
    audio, _ = librosa.load(str(path), sr=SAMPLE_RATE, mono=True)
    return transcribe(audio, instrument)
