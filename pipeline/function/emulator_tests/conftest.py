"""Fixtures for the emulator tests: real Firestore and Cloud Storage clients pointed at the Firebase emulators.

Run them with `./run_emulator_tests.sh`, which starts the emulators first. Without the emulators running, every test here is
skipped. Nothing here can reach a real project: the emulator host variables must be set, and the project is `demo-amphion`.
"""
from __future__ import annotations

import os
import sys
import uuid

import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))

PROJECT = "demo-amphion"
BUCKET = f"{PROJECT}.appspot.com"


def pytest_configure(config):
    config.addinivalue_line("markers", "no_emulator: runs without the emulators")


def pytest_collection_modifyitems(config, items):
    if not (os.environ.get("FIRESTORE_EMULATOR_HOST") and os.environ.get("FIREBASE_STORAGE_EMULATOR_HOST")):
        skip = pytest.mark.skip(reason="the Firebase emulators are not running (use run_emulator_tests.sh)")
        for item in items:
            if "no_emulator" not in item.keywords:
                item.add_marker(skip)


@pytest.fixture(scope="session")
def clients():
    os.environ.setdefault("GOOGLE_CLOUD_PROJECT", PROJECT)
    os.environ["STORAGE_EMULATOR_HOST"] = "http://" + os.environ["FIREBASE_STORAGE_EMULATOR_HOST"]
    from google.cloud import firestore, storage

    from adapters import CloudStorageAudio, FirestoreSongs

    db = firestore.Client(project=PROJECT)
    gcs = storage.Client(project=PROJECT)
    return db, gcs, FirestoreSongs(db), CloudStorageAudio(gcs)


@pytest.fixture
def ids():
    """A fresh pair of user ids and a song id per test, so tests never see each other's data."""
    token = uuid.uuid4().hex[:8]
    return f"alice-{token}", f"mallory-{token}", f"song-{token}"
