"""Cloud Run functions entry point: runs when an object is finalized in the Cloud Storage bucket (DD-05).

Deploy with `deploy.sh`, which builds `../Dockerfile` (the analysis stack and the Demucs model) and runs `on_upload` on Cloud
Run. Its trigger is the Eventarc event `google.cloud.storage.object.v1.finalized` on the bucket; the app never calls it (A2). All behavior is in `handler.py`. `on_watchdog` is called by Cloud Scheduler only
(P4-04); its behavior is in `stuck_songs.py`.
"""
from __future__ import annotations

import functools
import logging
import os
from datetime import datetime, timezone

import functions_framework

from handler import UploadEvent, handle_upload
from stuck_songs import sweep

logging.basicConfig(level=logging.INFO)


@functools.lru_cache(maxsize=1)
def _clients():
    # Created on the first event, not at import, so importing this module needs no credentials.
    from google.cloud import firestore, storage

    from adapters import CloudStorageAudio, FirestoreSongs

    return FirestoreSongs(firestore.Client()), CloudStorageAudio(storage.Client())


@functools.lru_cache(maxsize=1)
def _analyzer():
    # The P1 pipeline (P4-02), whose result is stored as chunks and then Ready (P4-03). Imported on the first event: the
    # watchdog shares this file but not the analysis stack.
    from google.cloud import firestore

    from analysis import pipeline_analyze
    from results import FirestoreResults

    return pipeline_analyze(FirestoreResults(firestore.Client()))


@functions_framework.cloud_event
def on_upload(cloud_event) -> None:
    data = cloud_event.data
    songs, audio = _clients()
    outcome = handle_upload(
        UploadEvent(bucket=data["bucket"], name=data["name"], generation=str(data["generation"]) if data.get("generation") else None),
        songs,
        audio,
        analyze=_analyzer(),
    )
    logging.info("upload handled: %s", outcome.value)


@functools.lru_cache(maxsize=1)
def _watchdog_clients():
    from google.cloud import firestore, storage

    from adapters import CloudStorageAudio, FirestoreStuckSongs

    return FirestoreStuckSongs(firestore.Client()), CloudStorageAudio(storage.Client())


@functions_framework.http
def on_watchdog(request):
    """Cloud Scheduler calls this every few minutes. It is deployed without public access, so only callers with the
    invoker role (the scheduler's service account) reach it."""
    songs, audio = _watchdog_clients()
    failed = sweep(songs, audio, os.environ["UPLOAD_BUCKET"], datetime.now(timezone.utc))
    logging.info("watchdog failed %d stuck songs", failed)
    return {"failed": failed}
