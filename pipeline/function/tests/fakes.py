"""Fakes and helpers for the upload-function unit tests. No Google libraries and no network."""
from __future__ import annotations

import io
import struct
import wave

import pytest

from handler import ObjectNotFound


def wav_bytes(seconds: float, rate: int = 8000) -> bytes:
    """A silent mono 8-bit WAV of the given length."""
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(1)
        w.setframerate(rate)
        w.writeframes(b"\x80" * int(round(seconds * rate)))
    return buffer.getvalue()


def m4a_bytes(seconds: float, timescale: int = 1000, version: int = 0) -> bytes:
    """A minimal MP4 container: an `ftyp` box and a `moov` box holding an `mvhd` with the given length. No audio inside."""

    def box(name: bytes, payload: bytes) -> bytes:
        return struct.pack(">I4s", 8 + len(payload), name) + payload

    duration = int(seconds * timescale)
    if version == 1:
        mvhd = bytes([1, 0, 0, 0]) + struct.pack(">QQIQ", 0, 0, timescale, duration) + b"\x00" * 80
    else:
        mvhd = bytes([0, 0, 0, 0]) + struct.pack(">IIII", 0, 0, timescale, duration) + b"\x00" * 80
    return box(b"ftyp", b"M4A \x00\x00\x00\x00M4A mp42isom") + box(b"free", b"\x00" * 16) + box(b"moov", box(b"mvhd", mvhd))


class FakeSongs:
    def __init__(self, records: dict[tuple[str, str], str] | None = None) -> None:
        self.records = dict(records or {})
        self.fail_on_mark = False

    def status(self, uid, song_id):
        return self.records.get((uid, song_id))

    def mark_failed(self, uid, song_id):
        if self.fail_on_mark:
            raise RuntimeError("firestore unavailable")
        if self.records.get((uid, song_id)) != "processing":
            return False
        self.records[(uid, song_id)] = "failed"
        return True


class FakeAudio:
    def __init__(self, objects: dict[str, bytes] | None = None) -> None:
        self.objects = dict(objects or {})
        self.deleted: list[tuple[str, str | None]] = []
        self.downloads = 0
        self.fail_delete = False
        self.reported_size: int | None = None  # lets a test claim a huge object without storing it

    def size(self, bucket, name, generation):
        if name not in self.objects:
            return None
        return self.reported_size if self.reported_size is not None else len(self.objects[name])

    def download(self, bucket, name, generation, dest):
        self.downloads += 1
        if name not in self.objects:
            raise ObjectNotFound(name)
        with open(dest, "wb") as f:
            f.write(self.objects[name])

    def delete(self, bucket, name, generation):
        if self.fail_delete:
            raise RuntimeError("storage unavailable")
        self.deleted.append((name, generation))
        self.objects.pop(name, None)


@pytest.fixture
def songs():
    return FakeSongs({("alice", "song1"): "processing"})


@pytest.fixture
def audio():
    return FakeAudio()
