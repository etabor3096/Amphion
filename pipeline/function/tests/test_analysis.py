"""The analysis hook (P4-02) with a fake pipeline: where its temporary files go, what is handed on, and failures."""
from __future__ import annotations

import logging
import os

from analysis import LoggedResults, pipeline_analyze, summary
from handler import Outcome, UploadEvent, handle_upload

from fakes import audio, songs, wav_bytes  # noqa: F401  (fixtures)

NAME = "uploads/alice/song1"


def document(guitar=3, bass=2, key="E", bpm=120.0, tuning=0.0):
    def part(n):
        return None if n is None else {"notes": [{"pitch": 40 + i} for i in range(n)]}

    return {"guitar": part(guitar), "bass": part(bass), "chords": [{"name": "E"}], "key": key, "bpm": bpm, "tuningOffsetCents": tuning}


class Kept:
    def __init__(self):
        self.saved = []

    def save(self, uid, song_id, doc):
        self.saved.append((uid, song_id, doc))


class FakePipeline:
    """Stands in for amphion_pipeline.run.analyze: records where it was asked to work and writes a 'part' there."""

    def __init__(self, result=None, error=None):
        self.result = result if result is not None else document()
        self.error = error
        self.calls = []

    def __call__(self, audio_path, *, tmp_root, timings):
        part = os.path.join(tmp_root, "amphion-x", "guitar.wav")
        os.makedirs(os.path.dirname(part))
        with open(part, "wb") as f:
            f.write(b"separated part")
        self.calls.append({"audio": audio_path, "tmp_root": tmp_root, "part": part, "audio_existed": os.path.exists(audio_path)})
        if self.error:
            raise self.error
        timings["total"] = 1.0
        return self.result


def run(songs, audio, analyze):
    return handle_upload(UploadEvent("bucket", NAME, "111"), songs, audio, analyze=analyze)


def test_the_result_is_handed_on_and_nothing_is_left_behind(songs, audio):
    audio.objects[NAME] = wav_bytes(30)
    kept, pipeline = Kept(), FakePipeline()
    assert run(songs, audio, pipeline_analyze(kept, run=pipeline)) is Outcome.ACCEPTED
    call = pipeline.calls[0]
    assert call["audio_existed"] and call["audio"].endswith(".wav")  # the copy is named by its real type for the decoder
    # The separated parts went into the job's own folder, and that folder is gone with everything in it (RC-03).
    assert os.path.dirname(call["audio"]) == call["tmp_root"]
    assert not os.path.exists(call["tmp_root"])
    assert kept.saved == [("alice", "song1", pipeline.result)]
    assert audio.deleted == [(NAME, "111")]
    assert songs.records[("alice", "song1")] == "processing"  # Ready is P4-03's, after every chunk is written (A5)


def test_a_pipeline_error_fails_the_song_with_no_result_and_no_leftovers(songs, audio):
    audio.objects[NAME] = wav_bytes(30)
    kept, pipeline = Kept(), FakePipeline(error=RuntimeError("separation failed"))
    assert run(songs, audio, pipeline_analyze(kept, run=pipeline)) is Outcome.FAILED
    assert kept.saved == []  # never a partial tab (RC-09)
    assert songs.records[("alice", "song1")] == "failed"
    assert not os.path.exists(pipeline.calls[0]["tmp_root"])
    assert audio.deleted == [(NAME, "111")]


def test_a_rejected_upload_never_reaches_the_pipeline(songs, audio):
    audio.objects[NAME] = wav_bytes(250)
    pipeline = FakePipeline()
    assert run(songs, audio, pipeline_analyze(Kept(), run=pipeline)) is Outcome.REJECTED
    assert pipeline.calls == []


def test_summary_says_not_found_and_unknown_and_holds_no_notes():
    s = summary(document(guitar=4, bass=None, key=None, bpm=None, tuning=None))
    assert s == {"guitar": 4, "bass": "not found", "chords": 1, "key": "Unknown", "bpm": "Unknown", "tuningOffsetCents": "Unknown"}


def test_logged_results_log_the_summary_only(caplog):
    with caplog.at_level(logging.INFO, logger="amphion.analysis"):
        LoggedResults().save("alice", "song1", document(bass=None))
    text = caplog.text
    assert "song1" in text and "'bass': 'not found'" in text
    assert "pitch" not in text and "alice" not in text  # no notes, and no user id in the log
