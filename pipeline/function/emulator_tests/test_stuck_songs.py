"""The watchdog against the Firestore and Cloud Storage emulators (P4-04): the collection-group query, the guarded update
and the leftover delete all run for real. The emulator cannot backdate a record, so the sweep is run as if 31 minutes had
passed."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone

from conftest import BUCKET


def later() -> datetime:
    return datetime.now(timezone.utc) + timedelta(minutes=31)


def make_song(db, uid: str, song_id: str, status: str) -> None:
    db.document(f"users/{uid}/songs/{song_id}").set(
        {"title": "Test", "duration": 30.0, "audioSha256": "0" * 64, "status": status}
    )


def status_of(db, uid: str, song_id: str):
    return db.document(f"users/{uid}/songs/{song_id}").get().get("status")


def test_a_stuck_song_ends_failed_and_its_upload_is_deleted(clients, ids):
    from stuck_songs import sweep

    db, gcs, _songs, audio = clients
    uid, other, song = ids
    make_song(db, uid, song, "processing")
    make_song(db, other, song + "-ready", "ready")
    gcs.bucket(BUCKET).blob(f"uploads/{uid}/{song}").upload_from_string(b"RIFF", content_type="audio/wav")

    from adapters import FirestoreStuckSongs

    failed = sweep(FirestoreStuckSongs(db), audio, BUCKET, later())

    assert failed >= 1
    assert status_of(db, uid, song) == "failed"
    assert status_of(db, other, song + "-ready") == "ready"
    assert gcs.bucket(BUCKET).get_blob(f"uploads/{uid}/{song}") is None


def test_a_song_changed_after_it_was_found_is_left_processing(clients, ids):
    from adapters import FirestoreStuckSongs

    db, _gcs, _songs, _audio = clients
    uid, _other, song = ids
    make_song(db, uid, song, "processing")
    stuck = FirestoreStuckSongs(db)
    found = next(s for s in stuck.processing() if s.uid == uid and s.song_id == song)

    # The user taps Retry (or renames the song) before the watchdog updates it.
    db.document(f"users/{uid}/songs/{song}").update({"title": "Renamed"})

    assert stuck.mark_failed_if_unchanged(found) is False
    assert status_of(db, uid, song) == "processing"


def test_a_song_within_its_time_is_left_alone(clients, ids):
    from adapters import FirestoreStuckSongs
    from stuck_songs import sweep

    db, _gcs, _songs, audio = clients
    uid, _other, song = ids
    make_song(db, uid, song, "processing")

    sweep(FirestoreStuckSongs(db), audio, BUCKET, datetime.now(timezone.utc))

    assert status_of(db, uid, song) == "processing"
