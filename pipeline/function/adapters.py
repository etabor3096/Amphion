"""The real song records and stored audio, behind the interfaces in `handler.py`.

Credentials: none are written here or anywhere in the repo (A7, RC-06). On Cloud Run the clients use the function's own
service account through Application Default Credentials. Against the Firebase emulators they use the emulator host
variables (`FIRESTORE_EMULATOR_HOST`, `STORAGE_EMULATOR_HOST`), which the client libraries read themselves.
"""
from __future__ import annotations

from google.api_core import exceptions as gexc
from google.cloud import firestore, storage

from handler import ObjectNotFound


def _generation(value: str | None) -> int | None:
    return int(value) if value else None


class FirestoreSongs:
    """Reads and updates `users/{uid}/songs/{songId}`. It writes `status` and nothing else (SCHEMA.md)."""

    def __init__(self, client: firestore.Client) -> None:
        self._db = client

    def _ref(self, uid: str, song_id: str) -> firestore.DocumentReference:
        return self._db.collection("users").document(uid).collection("songs").document(song_id)

    def status(self, uid: str, song_id: str) -> str | None:
        snapshot = self._ref(uid, song_id).get()
        return snapshot.get("status") if snapshot.exists else None

    def mark_failed(self, uid: str, song_id: str) -> bool:
        ref = self._ref(uid, song_id)

        @firestore.transactional
        def update(transaction: firestore.Transaction) -> bool:
            snapshot = ref.get(transaction=transaction)
            if not snapshot.exists or snapshot.get("status") != "processing":
                return False
            transaction.update(ref, {"status": "failed"})
            return True

        return update(self._db.transaction())


class CloudStorageAudio:
    """Reads and deletes the one object that triggered the function. It never writes audio (ARCHITECTURE.md, Allowed calls)."""

    def __init__(self, client: storage.Client) -> None:
        self._client = client

    def size(self, bucket: str, name: str, generation: str | None) -> int | None:
        blob = self._client.bucket(bucket).get_blob(name, generation=_generation(generation))
        return None if blob is None else int(blob.size or 0)

    def download(self, bucket: str, name: str, generation: str | None, dest: str) -> None:
        blob = self._client.bucket(bucket).blob(name, generation=_generation(generation))
        try:
            blob.download_to_filename(dest)
        except gexc.NotFound as error:
            raise ObjectNotFound(name) from error

    def delete(self, bucket: str, name: str, generation: str | None) -> None:
        # Delete the triggering generation only, so a newer upload of the same song (a Retry) is never removed before its
        # own event has been handled. Cloud Storage answers 404 or 412 when that generation is no longer the live object.
        wanted = _generation(generation)
        blob = self._client.bucket(bucket).blob(name, generation=wanted)
        try:
            blob.delete(if_generation_match=wanted)
        except (gexc.NotFound, gexc.PreconditionFailed):
            pass
