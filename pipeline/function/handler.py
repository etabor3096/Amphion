"""What the processing function does when an upload lands (P4-01, DD-05, RC-01, RC-03, RC-07).

This module is plain Python with no Google libraries: the song records and the stored audio are reached through the two
small interfaces below, so every path can be tested with in-memory fakes (`tests/`) and against the Firebase emulators
(`emulator_tests/`). `adapters.py` holds the real implementations.

The rule everything here serves (ARCHITECTURE.md A3, RC-03): the uploaded audio is deleted in a `finally` block on every
path, whatever happens to the job. The analysis (P4-02, `analysis.py`) runs through the `analyze` hook, inside the same
`try`, so the delete still runs after it, and an analysis error marks the song Failed.
"""
from __future__ import annotations

import logging
import os
import re
import tempfile
from dataclasses import dataclass
from enum import Enum
from typing import Callable, Protocol

from audio_check import AudioInfo, Rejected, check_limits, probe_audio

log = logging.getLogger("amphion.upload")

UPLOAD_PREFIX = "uploads/"
_UPLOAD_PATH = re.compile(r"^uploads/([^/]+)/([^/]+)$")


class ObjectNotFound(Exception):
    """The stored object is gone (already handled, or deleted by its owner)."""


class SongStore(Protocol):
    def status(self, uid: str, song_id: str) -> str | None:
        """The status of `users/{uid}/songs/{song_id}`, or None when that record does not exist."""

    def mark_failed(self, uid: str, song_id: str) -> bool:
        """Set the record to `failed` only if it is still `processing`. Return whether it changed."""


class AudioStore(Protocol):
    def size(self, bucket: str, name: str, generation: str | None) -> int | None:
        """Size in bytes, or None when the object does not exist."""

    def download(self, bucket: str, name: str, generation: str | None, dest: str) -> None:
        """Copy the object to the file `dest`. Raise ObjectNotFound when it is gone."""

    def delete(self, bucket: str, name: str, generation: str | None) -> None:
        """Delete the object (that generation only, when given). Not an error if it is already gone."""


@dataclass(frozen=True)
class UploadEvent:
    """The parts of a Cloud Storage "object finalized" event the function uses."""

    bucket: str
    name: str
    generation: str | None = None


class Outcome(str, Enum):
    IGNORED = "ignored"  # not an upload (for example artwork): left alone
    ACCEPTED = "accepted"  # checks passed; audio deleted
    REJECTED = "rejected"  # wrong type, too long or too large: record set Failed, audio deleted
    FAILED = "failed"  # unexpected error: record set Failed, audio deleted
    DISCARDED = "discarded"  # no processing record for this user: audio deleted, no record touched
    GONE = "gone"  # the object was already gone (a repeated event): nothing to do


Analyze = Callable[[str, str, str], None]
Probe = Callable[[str], AudioInfo]


def handle_upload(
    event: UploadEvent,
    songs: SongStore,
    audio: AudioStore,
    *,
    probe: Probe = probe_audio,
    analyze: Analyze | None = None,
) -> Outcome:
    """Handle one uploaded object. `analyze(path, uid, song_id)` runs the analysis on the checked local copy (P4-02);
    None skips it (the checks alone)."""
    # The trigger fires for every object in the bucket. Only audio under uploads/ is ours; artwork is kept and untouched.
    if not event.name.startswith(UPLOAD_PREFIX):
        log.info("ignored object outside uploads/")
        return Outcome.IGNORED

    # From here on the object is temporary audio, and it is deleted on every path.
    try:
        parsed = _UPLOAD_PATH.match(event.name)
        if parsed is None:
            log.warning("discarded upload with an unexpected path")
            return Outcome.DISCARDED
        uid, song_id = parsed.groups()

        # A6: do not trust the path alone. The record must exist under this same uid and still be waiting. Security rules
        # make the uid in the path the uploader's own; the record lookup below is under that uid only, so an upload can
        # never touch another user's song.
        status = songs.status(uid, song_id)
        if status is None:
            log.warning("discarded upload: no song record for this user (song %s)", song_id)
            return Outcome.DISCARDED
        if status != "processing":
            # For example a stray second upload for a song that is already Ready. Never flip its status.
            log.warning("discarded upload: song %s is %s, not processing", song_id, status)
            return Outcome.DISCARDED

        try:
            return _process(event, uid, song_id, audio, probe, analyze)
        except ObjectNotFound:
            log.info("object already gone for song %s; nothing to do", song_id)
            return Outcome.GONE
        except Rejected as rejection:
            log.warning("rejected song %s: %s", song_id, rejection)
            songs.mark_failed(uid, song_id)
            return Outcome.REJECTED
        except Exception:
            log.exception("job error for song %s", song_id)  # the error only: no audio data is ever logged (A3)
            songs.mark_failed(uid, song_id)
            return Outcome.FAILED
    finally:
        audio.delete(event.bucket, event.name, event.generation)


def _process(
    event: UploadEvent,
    uid: str,
    song_id: str,
    audio: AudioStore,
    probe: Probe,
    analyze: Analyze | None,
) -> Outcome:
    size = audio.size(event.bucket, event.name, event.generation)
    if size is None:
        raise ObjectNotFound(event.name)
    if size == 0:
        raise Rejected("empty")
    check_limits(size)  # too large: refuse before downloading anything

    # The local copy lives only in this temporary folder and is removed when the block ends.
    with tempfile.TemporaryDirectory(prefix="amphion-upload-") as folder:
        path = os.path.join(folder, "audio")
        audio.download(event.bucket, event.name, event.generation, path)
        info = probe(path)
        check_limits(size, info)
        log.info("song %s passed checks: %s, %.1f s", song_id, info.kind, info.seconds)
        if analyze is not None:
            # The decoder picks its reader from the extension (an M4A goes through ffmpeg), so name the copy by its real type,
            # which was read from its bytes above.
            named = f"{path}.{info.kind}"
            os.rename(path, named)
            analyze(named, uid, song_id)
    return Outcome.ACCEPTED
