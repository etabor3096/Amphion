"""P8-03 audit: a batch of 5 songs from one user leaves no audio under `uploads/` (RC-03, ARCHITECTURE.md A3).

The batch covers every way a job can end: two songs that succeed (stored and Ready), one forced exception inside the
analysis, one rejected upload (text that claims to be a WAV) and one timeout (a run killed before its `finally` block, so
only the watchdog can clean up). Every upload goes through `main.on_upload` with a real CloudEvent, except the timed-out one,
whose run never happens. The analysis result is the app's sample song, standing in for the pipeline so this runs in seconds.
"""
from __future__ import annotations

import io
import json
import os
import wave
from datetime import datetime, timedelta, timezone

from cloudevents.http import CloudEvent

from conftest import BUCKET

HERE = os.path.dirname(os.path.abspath(__file__))
SAMPLE = os.path.join(HERE, "..", "..", "..", "ios", "Services", "Sample", "sample-song.json")


def wav(seconds: float) -> bytes:
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(1)
        w.setframerate(8000)
        w.writeframes(b"\x80" * int(seconds * 8000))
    return buffer.getvalue()


def test_a_batch_of_five_songs_with_a_forced_failure_leaves_uploads_empty(clients, ids, monkeypatch):
    import main
    from adapters import FirestoreStuckSongs
    from analysis import pipeline_analyze
    from results import FirestoreResults
    from stuck_songs import sweep

    db, gcs, songs, audio = clients
    uid, _other, base = ids
    bucket = gcs.bucket(BUCKET)
    with open(SAMPLE) as f:
        document = json.load(f)

    def crash(path, tmp_root, timings):
        raise RuntimeError("forced failure")

    def succeed(path, tmp_root, timings):
        return document

    monkeypatch.setattr(main, "_clients", lambda: (songs, audio))

    def submit(song_id: str, data: bytes, run=None) -> None:
        """Creates the Processing record and uploads the file; `run` set means the function handles the upload."""
        db.document(f"users/{uid}/songs/{song_id}").set({
            "title": song_id, "duration": 22.25, "audioSha256": document["audioSha256"], "status": "processing",
        })
        name = f"uploads/{uid}/{song_id}"
        blob = bucket.blob(name)
        blob.upload_from_string(data, content_type="audio/wav")
        blob.reload()
        if run is None:
            return  # the run was killed at its timeout: its `finally` never ran
        monkeypatch.setattr(main, "_analyzer", lambda: pipeline_analyze(FirestoreResults(db), run=run))
        main.on_upload(CloudEvent(
            {"type": "google.cloud.storage.object.v1.finalized", "source": f"//storage/{BUCKET}"},
            {"bucket": BUCKET, "name": name, "generation": str(blob.generation)},
        ))

    batch = {
        f"{base}-ok-1": ("ready", wav(5), succeed),
        f"{base}-ok-2": ("ready", wav(5), succeed),
        f"{base}-forced": ("failed", wav(5), crash),
        f"{base}-rejected": ("failed", b"just some text, not audio" * 50, succeed),
        f"{base}-timeout": ("failed", wav(5), None),
    }
    for song_id, (_expected, data, run) in batch.items():
        submit(song_id, data, run)

    # Only the timed-out song's audio is still there, until the watchdog's next sweep (run as if 31 minutes had passed).
    assert [b.name for b in bucket.list_blobs(prefix=f"uploads/{uid}/")] == [f"uploads/{uid}/{base}-timeout"]
    sweep(FirestoreStuckSongs(db), audio, BUCKET, datetime.now(timezone.utc) + timedelta(minutes=31))

    assert list(bucket.list_blobs(prefix=f"uploads/{uid}/")) == []
    for song_id, (expected, _data, _run) in batch.items():
        assert db.document(f"users/{uid}/songs/{song_id}").get().get("status") == expected, song_id
