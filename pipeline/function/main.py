"""Cloud Run functions entry point: runs when an object is finalized in the Cloud Storage bucket (DD-05).

Deploy with `deploy.sh`. The trigger is the Eventarc event `google.cloud.storage.object.v1.finalized` on the bucket; the
app never calls this function (A2). All behavior is in `handler.py`.
"""
from __future__ import annotations

import functools
import logging

import functions_framework

from handler import UploadEvent, handle_upload

logging.basicConfig(level=logging.INFO)


@functools.lru_cache(maxsize=1)
def _clients():
    # Created on the first event, not at import, so importing this module needs no credentials.
    from google.cloud import firestore, storage

    from adapters import CloudStorageAudio, FirestoreSongs

    return FirestoreSongs(firestore.Client()), CloudStorageAudio(storage.Client())


@functions_framework.cloud_event
def on_upload(cloud_event) -> None:
    data = cloud_event.data
    songs, audio = _clients()
    outcome = handle_upload(
        UploadEvent(bucket=data["bucket"], name=data["name"], generation=str(data["generation"]) if data.get("generation") else None),
        songs,
        audio,
    )
    logging.info("upload handled: %s", outcome.value)
