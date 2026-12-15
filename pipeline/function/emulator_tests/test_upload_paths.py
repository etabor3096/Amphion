"""Every path of the upload function against the Firestore and Cloud Storage emulators (P4-01).

The function is entered through `main.on_upload` with a real CloudEvent, so the event parsing, the adapters and the handler
all run. Only the Eventarc delivery itself (cloud to function) is not covered; it cannot be emulated.
"""
from __future__ import annotations

import io
import wave

import pytest
from cloudevents.http import CloudEvent

from conftest import BUCKET


def wav(seconds: float) -> bytes:
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(1)
        w.setframerate(8000)
        w.writeframes(b"\x80" * int(seconds * 8000))
    return buffer.getvalue()


@pytest.fixture
def fn(clients, monkeypatch):
    import main

    _db, _gcs, songs, audio = clients
    monkeypatch.setattr(main, "_clients", lambda: (songs, audio))
    # These tests cover the checks on each path; the analysis itself runs in test_analysis_matches_cli.py.
    monkeypatch.setattr(main, "_analyzer", lambda: None)
    return main.on_upload


def upload(clients, name: str, data: bytes, content_type: str = "audio/wav") -> str:
    blob = clients[1].bucket(BUCKET).blob(name)
    blob.upload_from_string(data, content_type=content_type)
    blob.reload()
    return str(blob.generation)


def event(name: str, generation: str) -> CloudEvent:
    return CloudEvent(
        {"type": "google.cloud.storage.object.v1.finalized", "source": f"//storage/{BUCKET}"},
        {"bucket": BUCKET, "name": name, "generation": generation},
    )


def make_song(clients, uid: str, song_id: str, status: str = "processing") -> None:
    clients[0].document(f"users/{uid}/songs/{song_id}").set(
        {"title": "Test", "duration": 30.0, "audioSha256": "0" * 64, "status": status}
    )


def status_of(clients, uid: str, song_id: str):
    snap = clients[0].document(f"users/{uid}/songs/{song_id}").get()
    return snap.get("status") if snap.exists else None


def exists(clients, name: str) -> bool:
    return clients[1].bucket(BUCKET).blob(name).exists()


def test_valid_upload_moves_through_and_the_object_is_deleted(clients, fn, ids):
    alice, _, song = ids
    make_song(clients, alice, song)
    name = f"uploads/{alice}/{song}"
    fn(event(name, upload(clients, name, wav(20))))
    assert not exists(clients, name)
    assert status_of(clients, alice, song) == "processing"  # Ready is set only once the analysis (P4-02, P4-03) has run


def test_over_length_file_ends_failed_and_is_deleted(clients, fn, ids):
    alice, _, song = ids
    make_song(clients, alice, song)
    name = f"uploads/{alice}/{song}"
    fn(event(name, upload(clients, name, wav(250))))
    assert status_of(clients, alice, song) == "failed"
    assert not exists(clients, name)


def test_wrong_type_file_ends_failed_and_is_deleted(clients, fn, ids):
    alice, _, song = ids
    make_song(clients, alice, song)
    name = f"uploads/{alice}/{song}"
    fn(event(name, upload(clients, name, b"just some text, not audio" * 50, "audio/wav")))  # claims to be WAV
    assert status_of(clients, alice, song) == "failed"
    assert not exists(clients, name)


def test_upload_for_another_users_song_is_rejected_deleted_and_the_record_untouched(clients, fn, ids):
    alice, mallory, song = ids
    make_song(clients, alice, song)  # Alice's song; Mallory uploads to her own path with the same song id
    name = f"uploads/{mallory}/{song}"
    fn(event(name, upload(clients, name, wav(20))))
    assert not exists(clients, name)
    assert status_of(clients, alice, song) == "processing"
    assert status_of(clients, mallory, song) is None  # and no record was created for Mallory


def test_upload_for_a_ready_song_is_deleted_and_the_status_kept(clients, fn, ids):
    alice, _, song = ids
    make_song(clients, alice, song, status="ready")
    name = f"uploads/{alice}/{song}"
    fn(event(name, upload(clients, name, b"junk")))
    assert status_of(clients, alice, song) == "ready"
    assert not exists(clients, name)


def test_a_repeated_event_after_deletion_does_nothing(clients, fn, ids):
    alice, _, song = ids
    make_song(clients, alice, song)
    name = f"uploads/{alice}/{song}"
    generation = upload(clients, name, wav(20))
    fn(event(name, generation))
    fn(event(name, generation))  # Eventarc delivers at least once
    assert status_of(clients, alice, song) == "processing"


def test_artwork_is_left_alone(clients, fn, ids):
    alice, _, song = ids
    name = f"artwork/{alice}/{song}"
    generation = upload(clients, name, b"\xff\xd8\xff" + b"\x00" * 100, "image/jpeg")
    fn(event(name, generation))
    assert exists(clients, name)


def test_a_forced_exception_ends_failed_and_the_audio_is_gone(clients, ids):
    """P4-04: whatever goes wrong inside the job, the song shows Failed and no audio stays in the cloud."""
    from handler import Outcome, UploadEvent, handle_upload

    _db, gcs, songs, audio = clients
    uid, _other, song = ids
    make_song(clients, uid, song)
    name = f"uploads/{uid}/{song}"
    generation = upload(clients, name, wav(5))

    def crash(path, owner, song_id):
        raise RuntimeError("forced failure")

    outcome = handle_upload(UploadEvent(BUCKET, name, generation), songs, audio, analyze=crash)

    assert outcome is Outcome.FAILED
    assert status_of(clients, uid, song) == "failed"
    assert gcs.bucket(BUCKET).get_blob(name) is None
