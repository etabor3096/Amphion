"""The note model's convolutions on an Apple GPU, with MLX. PyTorch has no fast convolution for a Mac's CPU, so there they are about half of the
note model's time.

MLX and not PyTorch's `mps`: when the Apple GPU gives up on a command, the pinned PyTorch can go on with wrong numbers and say nothing
(https://github.com/pytorch/pytorch/issues/199680). MLX raises, and `note_model.py` then uses the CPU. Imported only where
`demucs-mlx` is installed (`requirements.txt`).
"""
from __future__ import annotations

import mlx.core as mx
import numpy as np
import torch

WINOGRAD_CHANNELS = 256  # MLX swaps a 3x3 convolution with this many channels, in and out together, for a faster, less exact one


def _array(weights: torch.Tensor) -> mx.array:
    return mx.array(weights.detach().contiguous().numpy())


def _convolve(x: mx.array, kernel: mx.array) -> mx.array:
    outputs, _, _, inputs = kernel.shape
    halves = mx.split(kernel, 2) if inputs + outputs >= WINOGRAD_CHANNELS else [kernel]
    return mx.concatenate([mx.conv2d(x, half, padding=1) for half in halves], axis=3)


def free_memory() -> None:
    """Give back the memory MLX keeps for its next step."""
    mx.clear_cache()


class Convolutions:
    """`_AcousticModel.convolutions` of one network whose normalizations have been folded in."""

    def __init__(self, blocks):
        self.blocks = [
            [(_array(conv.weight.permute(0, 2, 3, 1)), _array(conv.bias)) for conv in (block.conv1, block.conv2)] for block in blocks
        ]
        mx.eval(self.blocks)  # now, in this thread

    def __call__(self, spectrogram: torch.Tensor) -> torch.Tensor:
        """(1, 1, frames, 229) to (1, frames, 1792), in the CPU's memory."""
        x = mx.array(spectrogram[0].contiguous().numpy())[..., None]  # MLX keeps the channels last
        for block in self.blocks:
            for kernel, bias in block:
                x = mx.maximum(_convolve(x, kernel) + bias, 0)
            pieces, frames, bins, channels = x.shape
            x = x[:, :, : bins // 2 * 2].reshape(pieces, frames, bins // 2, 2, channels).mean(axis=3)
        x = x.transpose(0, 1, 3, 2).flatten(2)
        mx.eval(x)
        return torch.from_numpy(np.array(x))
