"""Stage 1: separate the guitar and bass parts from the mix (Demucs, 6-part model, DD-16)."""
from __future__ import annotations

import importlib.util
import logging
import os
from functools import lru_cache
from pathlib import Path

import numpy as np
import soundfile as sf
import torch
from demucs.apply import apply_model
from demucs.pretrained import get_model

MODEL_NAME = "htdemucs_6s"
INSTRUMENTS = ("guitar", "bass")
# What PyTorch, then MLX, say when the GPU is out of memory. The last one is any failure MLX gets from the Apple GPU while it works,
# such as the timeout seen when other programs were using it.
_GPU_FAILED = ("out of memory", "unable to allocate", "attempting to allocate", "command buffer execution failed")
HARMONIC_PARTS = ("bass", "other", "guitar", "piano")  # everything that carries chords; drums and vocals are left out
NON_STRING_PARTS = ("drums", "vocals", "other", "piano")

# A recording of a bass and nothing else (see `is_bass_alone`). On the benchmark's solo bass and on synthetic bass, at most
# 0.7% of the energy is above 400 Hz; every cut with a guitar in it, with or without drums, had at least 3.1%.
BASS_ALONE_SPLIT_HZ = 400.0
BASS_ALONE_MAX_HIGH_SHARE = 0.015
BASS_ALONE_MAX_OTHER_SHARE = 0.02

log = logging.getLogger("amphion_pipeline")


@lru_cache(maxsize=1)
def _model():
    model = get_model(MODEL_NAME)
    model.eval()
    return model


def pick_device() -> str:
    """Where Demucs runs: `AMPHION_DEVICE` (cpu, cuda, mlx or mps) if it is set, else an NVIDIA or Apple GPU if there is one, else
    the CPU. Cloud Run as deployed has no GPU, so it uses the CPU. `mlx` and `mps` are both the Apple GPU: `mlx` runs the same
    model through demucs-mlx, 1.7 to 2 times as fast as PyTorch's `mps`, and is used when that library is installed."""
    chosen = os.environ.get("AMPHION_DEVICE")
    if chosen:
        return chosen
    if torch.cuda.is_available():
        return "cuda"
    if not torch.backends.mps.is_available():
        return "cpu"
    return "mlx" if importlib.util.find_spec("demucs_mlx") else "mps"


@lru_cache(maxsize=1)
def _mlx_separator():
    from demucs_mlx.api import Separator  # Apple only, so it is not imported on Linux

    return Separator(MODEL_NAME, shifts=0, overlap=0.25)  # the same settings as in `_run_model`


def _run_mlx(sources: list[str], wav: torch.Tensor) -> torch.Tensor:
    import mlx.core as mx

    try:
        parts = _mlx_separator().separate_tensor(mx.array(wav.numpy()))[1]
        return torch.from_numpy(np.stack([np.array(parts[name]) for name in sources]))  # copies, so MLX's memory can go
    finally:
        mx.clear_cache()


def _run_model(model, wav: torch.Tensor) -> torch.Tensor:
    """Separate normalized (channels, samples) audio into (parts, channels, samples), on the CPU's memory."""

    def run(device: str) -> torch.Tensor:
        with torch.no_grad():  # not inference_mode: on the CPU it rounds differently, which moves a few borderline notes
            # shifts=0: Demucs's default (shifts=1) runs the model once at a RANDOM time offset, so the parts, and the notes
            # found in them, differ from run to run. shifts=0 runs it once with no offset: the same cost, and a repeatable
            # result, which the benchmark needs (RC-10).
            return apply_model(model, wav[None], shifts=0, device=device, split=True, overlap=0.25, progress=False)[0].cpu()

    device = pick_device()
    if device == "cpu":
        return run("cpu")
    try:
        return _run_mlx(model.sources, wav) if device == "mlx" else run(device)
    except RuntimeError as error:  # the GPU gave up: slower is better than a failed song
        if not any(words in str(error).lower() for words in _GPU_FAILED):
            raise
        log.warning("the GPU failed, separating on the CPU instead: %s", error)
        model.to("cpu")
        return run("cpu")
    finally:
        if device != "mlx":  # `_run_mlx` empties its own
            (torch.mps if device == "mps" else torch.cuda).empty_cache()


def is_bass_alone(mix: np.ndarray, sample_rate: int, non_string_parts: np.ndarray) -> bool:
    """True when the recording is a bass and nothing else, so separating it would only take notes away from it.

    `mix` is the mono recording. `non_string_parts` is the mono sum of the separated drums, vocals, piano and "other" parts.
    Both tests must pass: almost no energy above `BASS_ALONE_SPLIT_HZ` (any guitar has far more), and almost nothing in
    `non_string_parts` (which keeps a dull-sounding band recording out). When unsure the answer is False, and the
    separated parts are used as usual.
    """
    mix = np.asarray(mix, dtype=np.float64)
    energy = float(np.sum(mix**2))
    if energy <= 0.0:
        return False
    power = np.abs(np.fft.rfft(mix)) ** 2
    high = power[np.fft.rfftfreq(len(mix), 1.0 / sample_rate) > BASS_ALONE_SPLIT_HZ].sum() / power.sum()
    other = float(np.sum(np.asarray(non_string_parts, dtype=np.float64) ** 2)) / energy
    return bool(high < BASS_ALONE_MAX_HIGH_SHARE and other < BASS_ALONE_MAX_OTHER_SHARE)


def separate(stereo: np.ndarray, sample_rate: int, work_dir: Path) -> dict[str, Path]:
    """Write only the guitar and bass parts into `work_dir` and return their paths (see `separate_parts`)."""
    return separate_parts(stereo, sample_rate, work_dir)[0]


def separate_parts(stereo: np.ndarray, sample_rate: int, work_dir: Path) -> tuple[dict[str, Path], np.ndarray]:
    """Write only the guitar and bass parts into `work_dir`; return their paths and the harmonic mix.

    When the recording is a bass alone (`is_bass_alone`), the bass part is the recording itself and there is no guitar
    path: the separator puts much of a phone-recorded bass into its guitar part (benchmark: 34% of the energy).

    The harmonic mix is the mono sum of the bass, guitar, piano and "other" parts: the song without its drums and vocals,
    which is a cleaner input for chord recognition (benchmark P1-06: chord accuracy rose on all three songs). It stays in
    memory. The other parts are dropped in memory and never written. The caller owns `work_dir` and must delete it
    (RC-03): the parts are never stored anywhere else.
    """
    model = _model()
    if sample_rate != model.samplerate:
        raise ValueError(f"expected {model.samplerate} Hz audio, got {sample_rate} Hz")
    wav = torch.from_numpy(stereo)
    reference = wav.mean(0)
    wav = (wav - reference.mean()) / (reference.std() + 1e-8)  # same normalization the Demucs command line uses
    parts = _run_model(model, wav)
    parts = parts * (reference.std() + 1e-8) + reference.mean()
    non_string = sum(parts[model.sources.index(name)] for name in NON_STRING_PARTS).mean(0).numpy()
    if is_bass_alone(stereo.mean(axis=0), sample_rate, non_string):
        log.info("the recording is a bass alone: reading the bass notes from the recording itself, with no guitar part")
        wanted = {"bass": stereo}
    else:
        wanted = {name: parts[model.sources.index(name)].numpy() for name in INSTRUMENTS}
    paths = {}
    for name, samples in wanted.items():
        path = work_dir / f"{name}.wav"
        sf.write(path, samples.T, sample_rate)
        paths[name] = path
    harmonic = sum(parts[model.sources.index(name)] for name in HARMONIC_PARTS).mean(0).numpy().astype(np.float32)
    return paths, np.ascontiguousarray(harmonic)
