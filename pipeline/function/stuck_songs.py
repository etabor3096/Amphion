"""Marks songs stuck in Processing as Failed (P4-04, US-06, RC-09, RC-03).

A job that crashes or hits the function's timeout never reaches the `finally` in `handler.py`, and a phone that never
finished its upload never triggers the function at all. Either way the song would show Processing forever. Cloud
Scheduler calls `main.on_watchdog` every few minutes; it finds songs whose record has not changed for `STUCK_AFTER`, sets
them Failed and deletes any upload left behind for them, so the app shows Failed with Retry.

"Not changed" uses the record's own update time, which Firestore keeps; the app's Retry (Failed back to Processing)
updates it, so a retried song gets the full time again. No field is added to the record (A8). Like `handler.py`, this
module has no Google libraries: `adapters.py` implements the interfaces below.
"""
from __future__ import annotations

import logging
from dataclasses import dataclass
from datetime import datetime, timedelta
from typing import Iterable, Protocol

from handler import AudioStore

log = logging.getLogger("amphion.stuck")

# Longer than the function's own timeout (540 s in deploy.sh) plus a slow upload of the largest allowed file on a weak
# connection. A song still Processing after this has no job running for it.
STUCK_AFTER = timedelta(minutes=30)


@dataclass(frozen=True)
class ProcessingSong:
    uid: str
    song_id: str
    updated_at: datetime


class StuckSongs(Protocol):
    def processing(self) -> Iterable[ProcessingSong]:
        """Every song, of every user, whose status is `processing`."""

    def mark_failed_if_unchanged(self, song: ProcessingSong) -> bool:
        """Set the record to `failed` only if it is still `processing` and was not updated since `song.updated_at`.
        Return whether it changed."""


def sweep(songs: StuckSongs, audio: AudioStore, bucket: str, now: datetime, stuck_after: timedelta = STUCK_AFTER) -> int:
    """Fail every song stuck in Processing and delete its leftover upload. Return how many were failed."""
    failed = 0
    for song in songs.processing():
        if now - song.updated_at < stuck_after:
            continue
        try:
            if not songs.mark_failed_if_unchanged(song):
                continue  # retried or finished meanwhile
            failed += 1
            log.warning("song %s was stuck in processing; marked failed", song.song_id)
            # RC-03: no audio stays in the cloud once a job has failed. The live object only, whichever generation.
            audio.delete(bucket, f"uploads/{song.uid}/{song.song_id}", None)
        except Exception:
            # One bad record must not stop the sweep; the next run tries it again.
            log.exception("watchdog could not fail song %s", song.song_id)
    return failed
