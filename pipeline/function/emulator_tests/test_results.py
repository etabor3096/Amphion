"""P4-03 against the Firestore and Storage emulators: an upload goes through `main.on_upload`, the analysis result (the
app's sample song, standing in for the pipeline so this runs in seconds) is written as chunks, and only then is the song
Ready.

It also keeps `ios/AmphionTests/Fixtures/sample-song-firestore.json` honest: that file is exactly what this test finds in
Firestore, and the Swift tests decode it and load it back from the emulator. `AMPHION_WRITE_FIXTURE=1` rewrites it.
"""
from __future__ import annotations

import io
import json
import os
import wave

import pytest
from cloudevents.http import CloudEvent

from conftest import BUCKET

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
SAMPLE = os.path.join(REPO, "ios", "Services", "Sample", "sample-song.json")
FIXTURE = os.path.join(REPO, "ios", "AmphionTests", "Fixtures", "sample-song-firestore.json")


def sample() -> dict:
    with open(SAMPLE) as f:
        return json.load(f)


def wav(seconds: float) -> bytes:
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(1)
        w.setframerate(8000)
        w.writeframes(b"\x80" * int(seconds * 8000))
    return buffer.getvalue()


@pytest.fixture
def run_upload(clients, monkeypatch):
    """Uploads a short WAV for a Processing song and runs the function on it, with `result` as the analysis output."""
    import main
    from analysis import pipeline_analyze
    from results import FirestoreResults

    db, gcs, songs, audio = clients
    monkeypatch.setattr(main, "_clients", lambda: (songs, audio))

    def run(uid: str, song_id: str, result: dict, results=None) -> None:
        results = results or FirestoreResults(db)
        monkeypatch.setattr(main, "_analyzer", lambda: pipeline_analyze(results, run=lambda path, tmp_root, timings: result))
        db.document(f"users/{uid}/songs/{song_id}").set({
            "title": "Sample", "duration": 22.25, "audioSha256": result["audioSha256"], "status": "processing",
        })
        name = f"uploads/{uid}/{song_id}"
        blob = gcs.bucket(BUCKET).blob(name)
        blob.upload_from_string(wav(5), content_type="audio/wav")
        blob.reload()
        main.on_upload(CloudEvent(
            {"type": "google.cloud.storage.object.v1.finalized", "source": f"//storage/{BUCKET}"},
            {"bucket": BUCKET, "name": name, "generation": str(blob.generation)},
        ))

    return run


def stored(db, uid: str, song_id: str) -> tuple[dict | None, dict[str, dict]]:
    song = db.document(f"users/{uid}/songs/{song_id}").get()
    chunks = {d.id: d.to_dict() for d in db.collection(f"users/{uid}/songs/{song_id}/tabs").stream()}
    return (song.to_dict() if song.exists else None), chunks


def test_a_result_is_stored_as_chunks_and_the_song_becomes_ready(clients, ids, run_upload):
    from results import join

    db = clients[0]
    alice, _, song_id = ids
    document = sample()
    run_upload(alice, song_id, document)

    record, chunks = stored(db, alice, song_id)
    assert record["status"] == "ready"
    assert {k: record[k] for k in ("key", "bpm", "tuningOffsetCents", "beatsPerBar", "chunkCount", "parts", "schemaVersion")} == {
        "key": document["key"], "bpm": document["bpm"], "tuningOffsetCents": document["tuningOffsetCents"],
        "beatsPerBar": document["beatsPerBar"], "chunkCount": 1, "parts": ["guitar", "bass"], "schemaVersion": 1,
    }
    assert sorted(chunks) == ["bass_0", "chords_0", "guitar_0"]
    assert join(record, chunks, record["audioSha256"]) == document
    assert not clients[1].bucket(BUCKET).blob(f"uploads/{alice}/{song_id}").exists()

    fixture = {"song": {k: v for k, v in record.items() if k != "createdAt"}, "tabs": chunks}
    if os.environ.get("AMPHION_WRITE_FIXTURE"):
        os.makedirs(os.path.dirname(FIXTURE), exist_ok=True)
        with open(FIXTURE, "w") as f:
            json.dump(fixture, f, indent=1, sort_keys=True)
            f.write("\n")
    with open(FIXTURE) as f:
        assert json.load(f) == json.loads(json.dumps(fixture)), "rerun with AMPHION_WRITE_FIXTURE=1"


def test_a_failed_write_leaves_no_chunks_and_the_song_failed(clients, ids, run_upload):
    from results import FirestoreResults

    class Failing(FirestoreResults):
        def save(self, uid, song_id, document):
            # The batch is built but never committed, as when Firestore is unreachable at that moment.
            batch = self._db.batch()
            batch.set(self._song(uid, song_id).collection("tabs").document("guitar_0"), {"notes": []})
            raise RuntimeError("Firestore unavailable")

    db = clients[0]
    alice, _, song_id = ids
    run_upload(alice, song_id, sample(), results=Failing(db))

    record, chunks = stored(db, alice, song_id)
    assert record["status"] == "failed"  # never Ready without its chunks (A5)
    assert chunks == {}


def test_a_song_deleted_during_the_job_keeps_no_chunks(clients, ids, run_upload):
    from results import FirestoreResults

    db = clients[0]

    class DeletedMeanwhile(FirestoreResults):
        def save(self, uid, song_id, document):
            self._song(uid, song_id).delete()  # the owner deletes the song while it is analyzed
            return super().save(uid, song_id, document)

    alice, _, song_id = ids
    run_upload(alice, song_id, sample(), results=DeletedMeanwhile(db))

    record, chunks = stored(db, alice, song_id)
    assert record is None
    assert chunks == {}


def test_a_duplicate_delivery_after_ready_keeps_the_tab(clients, ids, run_upload):
    """The same upload event delivered again after the first run made the song Ready (Pub/Sub redelivery) must not
    remove the chunks: on the real project this left a Ready song with an empty tab."""
    from results import FirestoreResults

    db = clients[0]
    alice, _, song_id = ids
    document = sample()
    run_upload(alice, song_id, document)
    _, first = stored(db, alice, song_id)
    assert sorted(first) == ["bass_0", "chords_0", "guitar_0"]

    # A late duplicate run reaches save() with the song already Ready.
    assert FirestoreResults(db).save(alice, song_id, document) is False
    record, chunks = stored(db, alice, song_id)
    assert record["status"] == "ready"
    assert chunks == first


def test_a_duplicate_that_loses_the_race_keeps_the_tab(clients, ids, run_upload):
    """Two runs of the same upload both saw Processing; the other one set Ready before this one's transaction."""
    from results import FirestoreResults

    class SawProcessing(FirestoreResults):
        @staticmethod
        def _still_processing(song) -> bool:
            return True  # its first check ran before the winner committed

    db = clients[0]
    alice, _, song_id = ids
    document = sample()
    run_upload(alice, song_id, document)
    _, first = stored(db, alice, song_id)

    assert SawProcessing(db).save(alice, song_id, document) is False
    record, chunks = stored(db, alice, song_id)
    assert record["status"] == "ready"
    assert chunks == first


def test_a_second_result_replaces_the_first_without_leftover_chunks(clients, ids):
    from results import FirestoreResults, join

    db = clients[0]
    alice, _, song_id = ids
    ref = db.document(f"users/{alice}/songs/{song_id}")
    results = FirestoreResults(db)

    long_song = sample()
    long_song["downbeats"] = [i * 1.0 for i in range(40)]  # 40 bars: 3 chunks
    long_song["beats"] = list(long_song["downbeats"])
    long_song["duration"] = 40.0
    ref.set({"status": "processing", "audioSha256": long_song["audioSha256"]})
    assert results.save(alice, song_id, long_song)

    ref.update({"status": "processing"})  # as after a Retry
    short_song = sample()
    short_song["bass"] = None
    assert results.save(alice, song_id, short_song)

    record, chunks = stored(db, alice, song_id)
    assert sorted(chunks) == ["chords_0", "guitar_0"]
    assert join(record, chunks, record["audioSha256"]) == short_song
