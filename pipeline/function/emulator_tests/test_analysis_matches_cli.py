"""P4-02: a benchmark song run through the whole function gives the same RC-20 document as the command line.

The function is entered through `main.on_upload` with a real CloudEvent, against the Firestore and Cloud Storage emulators,
with the real pipeline. The command line (`python -m amphion_pipeline`) is run on the same file in a separate process, and
the two documents must be equal.

Opt-in, because it needs the full analysis stack (../../requirements.txt) and the private benchmark audio (OD-04), and takes
a few minutes per song:

    AMPHION_BENCHMARK_AUDIO=<folder with the trimmed benchmark files> PYTHON=<pipeline venv python> ./run_emulator_tests.sh

`AMPHION_BENCHMARK_SONGS` picks the files (default: an upload with guitar and bass, and a guitar-alone phone recording).
"""
from __future__ import annotations

import glob
import json
import os
import subprocess
import sys
import tempfile

import pytest
from cloudevents.http import CloudEvent

from conftest import BUCKET

AUDIO_DIR = os.environ.get("AMPHION_BENCHMARK_AUDIO")
SONGS = os.environ.get("AMPHION_BENCHMARK_SONGS", "maple-syrup.mp3 la-jolla.m4a").split()
PIPELINE_DIR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

pytestmark = pytest.mark.skipif(not AUDIO_DIR, reason="set AMPHION_BENCHMARK_AUDIO to run the pipeline on benchmark songs")


class Kept:
    def __init__(self):
        self.saved = []

    def save(self, uid, song_id, document):
        self.saved.append((uid, song_id, document))


def cli_document(path: str) -> dict:
    with tempfile.TemporaryDirectory() as folder:
        out = os.path.join(folder, "result.json")
        subprocess.run([sys.executable, "-m", "amphion_pipeline", path, "-o", out], cwd=PIPELINE_DIR, check=True)
        with open(out) as f:
            return json.load(f)


def job_leftovers() -> set[str]:
    root = tempfile.gettempdir()
    return set(glob.glob(os.path.join(root, "amphion-upload-*"))) | set(glob.glob(os.path.join(root, "amphion-*")))


@pytest.mark.parametrize("song", SONGS)
def test_function_result_equals_cli_result(clients, ids, monkeypatch, song):
    sys.path.insert(0, PIPELINE_DIR)
    import main
    from analysis import pipeline_analyze

    db, gcs, songs, audio = clients
    kept = Kept()
    monkeypatch.setattr(main, "_clients", lambda: (songs, audio))
    monkeypatch.setattr(main, "_analyzer", lambda: pipeline_analyze(kept))

    alice, _, song_id = ids
    db.document(f"users/{alice}/songs/{song_id}").set({"title": song, "status": "processing"})
    name = f"uploads/{alice}/{song_id}"
    blob = gcs.bucket(BUCKET).blob(name)
    path = os.path.join(AUDIO_DIR, song)
    blob.upload_from_filename(path)
    blob.reload()

    before = job_leftovers()
    main.on_upload(
        CloudEvent(
            {"type": "google.cloud.storage.object.v1.finalized", "source": f"//storage/{BUCKET}"},
            {"bucket": BUCKET, "name": name, "generation": str(blob.generation)},
        )
    )

    # Only the result left the job: no upload, no separated part and no other object in Storage, no folder in temp (RC-03).
    assert [b.name for b in gcs.list_blobs(BUCKET, prefix=f"uploads/{alice}/")] == []
    assert [b.name for b in gcs.list_blobs(BUCKET) if alice in b.name] == []
    assert job_leftovers() - before == set()
    assert db.document(f"users/{alice}/songs/{song_id}").get().get("status") == "processing"  # Ready is P4-03's

    assert len(kept.saved) == 1
    uid, saved_id, document = kept.saved[0]
    assert (uid, saved_id) == (alice, song_id)
    expected = cli_document(path)
    assert document == expected

    # A part with no notes is reported as not found (null), never as an empty tab.
    for part in ("guitar", "bass"):
        assert document[part] is None or len(document[part]["notes"]) > 0
    summary = {p: ("not found" if document[p] is None else len(document[p]["notes"])) for p in ("guitar", "bass")}
    print(f"\n{song}: guitar {summary['guitar']}, bass {summary['bass']}, key {document['key']}, bpm {document['bpm']}, "
          f"tuning {document['tuningOffsetCents']}")
