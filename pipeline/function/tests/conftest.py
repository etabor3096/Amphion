"""Fixtures for the upload-function unit tests."""
from __future__ import annotations

import os
import sys

import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))  # the function's modules are flat, as Cloud Run needs them

from fakes import FakeAudio, FakeSongs  # noqa: E402


@pytest.fixture
def songs():
    return FakeSongs({("alice", "song1"): "processing"})


@pytest.fixture
def audio():
    return FakeAudio()
