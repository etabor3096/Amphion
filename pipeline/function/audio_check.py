"""Re-check an uploaded file's type and length on the server (RC-07).

The app checks the same things before it uploads, but the function never trusts the app: it looks at the bytes. The type
comes from the file's own header, not from the upload's content type, which the sender chooses. The length is measured
from the file, not read from the song record.

Dependencies: the standard library, plus `soundfile` (already in the pipeline stack) for WAV and MP3. M4A length is read
from the file's own header, so no decoder or ffmpeg is needed for this step.
"""
from __future__ import annotations

import os
import struct
from dataclasses import dataclass

# RC-07, as changed on 2026-12-01 (docs/decisions/RC-07-song-limit-4-05.md): 245 s plus the 0.2 s MP3 encoder allowance
# the app uses (`SongLength.encoderPadding`). The same number is in firebase/firestore.rules.
MAX_SECONDS = 245.2

# The same ceiling as firebase/storage.rules.
MAX_BYTES = 150 * 1024 * 1024


class Rejected(Exception):
    """The upload is not an acceptable song. `reason` is a short code that is safe to log."""

    def __init__(self, reason: str, detail: str = "") -> None:
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason
        self.detail = detail


@dataclass(frozen=True)
class AudioInfo:
    kind: str  # "wav", "mp3" or "m4a"
    seconds: float


_M4A_BRANDS = {b"M4A ", b"M4B ", b"mp41", b"mp42", b"isom", b"iso2"}


def sniff_kind(header: bytes) -> str | None:
    """Return "wav", "mp3" or "m4a" from the first bytes of a file, or None for anything else."""
    if len(header) >= 12 and header[0:4] == b"RIFF" and header[8:12] == b"WAVE":
        return "wav"
    if len(header) >= 12 and header[4:8] == b"ftyp" and header[8:12] in _M4A_BRANDS:
        return "m4a"
    if header[0:3] == b"ID3":
        return "mp3"
    # An MPEG audio frame starts with 11 set bits; the version and layer fields must not be the reserved values.
    if len(header) >= 2 and header[0] == 0xFF and (header[1] & 0xE0) == 0xE0:
        version = (header[1] >> 3) & 0x3
        layer = (header[1] >> 1) & 0x3
        if version != 0x1 and layer != 0x0:
            return "mp3"
    return None


def _m4a_seconds(path: str) -> float:
    """Length from the movie header (`moov` > `mvhd`), without decoding."""
    with open(path, "rb") as f:
        end = os.fstat(f.fileno()).st_size

        def find(box_name: bytes, start: int, stop: int) -> tuple[int, int] | None:
            pos = start
            while pos + 8 <= stop:
                f.seek(pos)
                size, name = struct.unpack(">I4s", f.read(8))
                header = 8
                if size == 1:
                    size = struct.unpack(">Q", f.read(8))[0]
                    header = 16
                elif size == 0:
                    size = stop - pos
                if size < header:
                    return None
                if name == box_name:
                    return pos + header, min(pos + size, stop)
                pos += size
            return None

        moov = find(b"moov", 0, end)
        mvhd = find(b"mvhd", *moov) if moov else None
        if mvhd is None:
            raise Rejected("unreadable", "no movie header")
        f.seek(mvhd[0])
        version = f.read(1)[0]
        f.seek(mvhd[0] + 4)
        if version == 1:
            _created, _modified, timescale, duration = struct.unpack(">QQIQ", f.read(28))
        else:
            _created, _modified, timescale, duration = struct.unpack(">IIII", f.read(16))
    if timescale == 0:
        raise Rejected("unreadable", "zero timescale")
    return duration / timescale


def _soundfile_seconds(path: str) -> float:
    import soundfile  # imported here so the rest of the function loads without it

    try:
        return float(soundfile.info(path).duration)
    except Exception as error:  # soundfile raises its own error type for files it cannot read
        raise Rejected("unreadable", type(error).__name__) from error


def probe_audio(path: str) -> AudioInfo:
    """Work out what a downloaded file is and how long it is, or raise `Rejected`."""
    with open(path, "rb") as f:
        header = f.read(16)
    kind = sniff_kind(header)
    if kind is None:
        raise Rejected("wrong-type")
    try:
        seconds = _m4a_seconds(path) if kind == "m4a" else _soundfile_seconds(path)
    except (struct.error, IndexError, OSError) as error:
        raise Rejected("unreadable", type(error).__name__) from error
    if not seconds > 0:
        raise Rejected("unreadable", "no audio")
    return AudioInfo(kind=kind, seconds=seconds)


def check_limits(size_bytes: int | None, info: AudioInfo | None = None) -> None:
    """Raise `Rejected` when the file is too big or too long. Call with the size first, then again with the info."""
    if size_bytes is not None and size_bytes > MAX_BYTES:
        raise Rejected("too-large", f"{size_bytes} bytes")
    if info is not None and info.seconds > MAX_SECONDS:
        raise Rejected("too-long", f"{info.seconds:.1f} s")
