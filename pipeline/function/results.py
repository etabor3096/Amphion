"""Storing a finished analysis (P4-03): the RC-20 document split into Firestore chunks, then the song set Ready, last.

The stored format is described in `firebase/SCHEMA.md`; this module is what writes it. A Firestore document holds at most
1 MiB, so the tab is split by bar range (RC-20): chunk `i` of every part covers the same stretch of the song,
`BARS_PER_CHUNK` bars from the downbeat that starts it, or `SECONDS_PER_CHUNK` seconds when no bar was found.

    users/{uid}/songs/{songId}/tabs/guitar_{i}   notes of the guitar tab that start in chunk i
    users/{uid}/songs/{songId}/tabs/bass_{i}     notes of the bass tab that start in chunk i
    users/{uid}/songs/{songId}/tabs/chords_{i}   chord segments, beats and downbeats that start in chunk i

A part that was not found (null in RC-20) has no chunks at all, and the record's `parts` leaves it out. Notes and chords
keep their RC-20 shape exactly, so joining the chunks back gives the same document (`join`).

Order (ARCHITECTURE.md A5, RC-09): every chunk is written in one batch, which Firestore applies all together or not at
all. Only then is the record set to `ready`, in a transaction that checks it is still `processing`, with the key, tempo,
tuning and the counts the app needs to know it has every chunk. A song deleted meanwhile gets its chunks removed again.

The same update sets `flaggedCount`: how many notes and chords are below their low-confidence threshold (P6-01, OQ-01).
The thresholds are read from `confidence.json` (`pipeline/confidence.json`, copied next to this file in the container).

This module needs no Google library to split and join; `FirestoreResults` is the one class that talks to Firestore.
"""
from __future__ import annotations

import bisect
import json
import logging
from pathlib import Path

log = logging.getLogger("amphion.results")

SCHEMA_VERSION = 1  # the RC-20 version the chunks carry (pipeline/rc20.schema.json)
BARS_PER_CHUNK = 16
SECONDS_PER_CHUNK = 30.0  # when the song has no bars
MAX_CHUNK_BYTES = 500 * 1000  # the Issue's limit, well under Firestore's 1 MiB document limit
NOTE_PARTS = ("guitar", "bass")
CHORDS = "chords"


_CONFIDENCE_FILE = "confidence.json"


def load_thresholds() -> dict[str, float]:
    """The low-confidence thresholds, `{"note": ..., "chord": ...}`, from `confidence.json`.

    In the container the file sits next to this module; in the repo it is `pipeline/confidence.json`, one folder up.
    """
    here = Path(__file__).resolve().parent
    for folder in (here, here.parent):
        path = folder / _CONFIDENCE_FILE
        if path.is_file():
            config = json.loads(path.read_text())
            return {"note": float(config["noteThreshold"]), "chord": float(config["chordThreshold"])}
    raise FileNotFoundError(f"{_CONFIDENCE_FILE} not found next to {__file__} or one folder up")


def is_low_confidence(item: dict, threshold: float) -> bool:
    """A note or chord the app marks "?": below its threshold and not edited or confirmed by the user (RC-20).
    A chord with no confidence (stored before P6-01) is never marked."""
    return not item["edited"] and item["confidence"] is not None and item["confidence"] < threshold


def flagged_count(document: dict, thresholds: dict[str, float]) -> int:
    """How many notes (both parts) and chords of an RC-20 document are low-confidence."""
    notes = [n for p in NOTE_PARTS if document[p] is not None for n in document[p]["notes"]]
    return sum(is_low_confidence(n, thresholds["note"]) for n in notes) + sum(
        is_low_confidence(c, thresholds["chord"]) for c in document["chords"]
    )


class ChunkTooLarge(Exception):
    """A chunk would be over MAX_CHUNK_BYTES. The job fails rather than store a tab the app could not load."""


def chunk_starts(document: dict) -> list[float]:
    """The time each chunk starts. The first always starts at 0, so nothing before the first downbeat is lost."""
    downbeats = document["downbeats"]
    if downbeats:
        starts = [0.0] + [float(t) for t in downbeats[BARS_PER_CHUNK::BARS_PER_CHUNK]]
    else:
        count = max(1, int(-(-document["duration"] // SECONDS_PER_CHUNK)))  # ceiling
        starts = [i * SECONDS_PER_CHUNK for i in range(count)]
    return starts


def _index(starts: list[float], time: float) -> int:
    return max(0, bisect.bisect_right(starts, time) - 1)


def split(document: dict, thresholds: dict[str, float] | None = None) -> tuple[dict[str, dict], dict]:
    """Split an RC-20 document into `{chunk id: fields}` and the fields the record gets when it becomes Ready.

    `thresholds` defaults to `load_thresholds()`."""
    thresholds = load_thresholds() if thresholds is None else thresholds
    starts = chunk_starts(document)
    ends = starts[1:] + [float(document["duration"])]
    has_bars = bool(document["downbeats"])

    def base(part: str, i: int) -> dict:
        return {
            "schemaVersion": SCHEMA_VERSION,
            "part": part,
            "index": i,
            "startTime": starts[i],
            "endTime": ends[i],
            "firstBar": i * BARS_PER_CHUNK if has_bars else None,
        }

    chunks: dict[str, dict] = {}
    parts = [p for p in NOTE_PARTS if document[p] is not None]
    for part in parts:
        for i in range(len(starts)):
            chunks[f"{part}_{i}"] = {**base(part, i), "notes": []}
        for note in document[part]["notes"]:
            chunks[f"{part}_{_index(starts, note['startTime'])}"]["notes"].append(note)

    for i in range(len(starts)):
        chunks[f"{CHORDS}_{i}"] = {**base(CHORDS, i), "chords": [], "beats": [], "downbeats": []}
    for chord in document["chords"]:
        chunks[f"{CHORDS}_{_index(starts, chord['startTime'])}"]["chords"].append(chord)
    for key in ("beats", "downbeats"):
        for time in document[key]:
            chunks[f"{CHORDS}_{_index(starts, time)}"][key].append(time)

    for chunk_id, fields in chunks.items():
        size = document_size(chunk_id, fields)
        if size > MAX_CHUNK_BYTES:
            raise ChunkTooLarge(f"{chunk_id} would be {size} bytes")

    record = {
        "status": "ready",
        "schemaVersion": SCHEMA_VERSION,
        "key": document["key"],
        "bpm": document["bpm"],
        "tuningOffsetCents": document["tuningOffsetCents"],
        "beatsPerBar": document["beatsPerBar"],
        "chunkCount": len(starts),
        "parts": parts,
        "flaggedCount": flagged_count(document, thresholds),
    }
    return chunks, record


def join(record: dict, chunks: dict[str, dict], audio_sha256: str) -> dict:
    """The RC-20 document back from a Ready record and its chunks (the app does the same in Swift). Raises KeyError
    when a chunk is missing."""
    count = record["chunkCount"]

    def ordered(part: str) -> list[dict]:
        return [chunks[f"{part}_{i}"] for i in range(count)]

    grid = ordered(CHORDS)
    document = {
        "schemaVersion": record["schemaVersion"],
        "audioSha256": audio_sha256,
        "duration": grid[-1]["endTime"],
        "key": record["key"],
        "bpm": record["bpm"],
        "tuningOffsetCents": record["tuningOffsetCents"],
        "beatsPerBar": record["beatsPerBar"],
        "beats": [t for c in grid for t in c["beats"]],
        "downbeats": [t for c in grid for t in c["downbeats"]],
        "chords": [ch for c in grid for ch in c["chords"]],
    }
    for part in NOTE_PARTS:
        document[part] = {"notes": [n for c in ordered(part) for n in c["notes"]]} if part in record["parts"] else None
    return document


def document_size(doc_id: str, fields: dict) -> int:
    """Firestore's stored size of a document, by its published rules (cloud.google.com/firestore/docs/storage-size).
    The name counts only the chunk id plus the fixed 16 bytes and a generous allowance for the path above it."""
    path_allowance = 200  # users/{uid}/songs/{songId}/tabs: ids are far shorter than this

    def value(v) -> int:
        if v is None or isinstance(v, bool):
            return 1
        if isinstance(v, (int, float)):
            return 8
        if isinstance(v, str):
            return len(v.encode()) + 1
        if isinstance(v, list):
            return sum(value(x) for x in v)
        if isinstance(v, dict):
            return sum(len(k.encode()) + 1 + value(x) for k, x in v.items())
        raise TypeError(type(v))

    return len(doc_id.encode()) + 1 + path_allowance + 16 + value(fields) + 32


class FirestoreResults:
    """Writes the chunks, then sets the record Ready (A5). The `Results` interface of `analysis.py`."""

    def __init__(self, client) -> None:
        self._db = client

    def _song(self, uid: str, song_id: str):
        return self._db.collection("users").document(uid).collection("songs").document(song_id)

    @staticmethod
    def _still_processing(song) -> bool:
        current = song.get()
        return current.exists and current.get("status") == "processing"

    def save(self, uid: str, song_id: str, document: dict) -> bool:
        from google.cloud import firestore

        chunks, record = split(document)
        song = self._song(uid, song_id)
        tabs = song.collection("tabs")

        # The same upload event can be delivered more than once (Pub/Sub redelivers until the run answers). A run that
        # finds the song already Ready, failed or deleted writes nothing: the chunks there belong to the run that won.
        if not self._still_processing(song):
            log.warning("song %s is no longer processing; result not stored", song_id)
            return False

        # One batch: every chunk, and the removal of any chunk an earlier result had that this one does not.
        batch = self._db.batch()
        for chunk_id, fields in chunks.items():
            batch.set(tabs.document(chunk_id), fields)
        for stale in tabs.list_documents():
            if stale.id not in chunks:
                batch.delete(stale)
        batch.commit()

        @firestore.transactional
        def mark_ready(transaction) -> str:
            snapshot = song.get(transaction=transaction)
            if not snapshot.exists:
                return "deleted"
            status = snapshot.get("status")
            if status != "processing":
                return status
            transaction.update(song, record)
            return "ready-now"

        outcome = mark_ready(self._db.transaction())
        if outcome == "ready-now":
            log.info("song %s ready: %d chunks per part, parts %s", song_id, record["chunkCount"], record["parts"])
            return True

        if outcome == "ready":
            # Another delivery of the same upload finished first, between the check above and this write. Its chunks
            # have the same ids and come from the same audio, so removing ours would leave a Ready song with no tab.
            log.warning("song %s was made ready by another run; chunks kept", song_id)
            return False

        # Deleted, or failed by the watchdog, while the job ran: nobody will read these chunks.
        log.warning("song %s is no longer processing; its chunks were removed", song_id)
        cleanup = self._db.batch()
        for chunk_id in chunks:
            cleanup.delete(tabs.document(chunk_id))
        cleanup.commit()
        return False
