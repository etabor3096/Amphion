"""Every path through the upload function (P4-01), using in-memory fakes."""
from __future__ import annotations

import pytest

from handler import Outcome, UploadEvent, handle_upload

from fakes import FakeAudio, FakeSongs, audio, m4a_bytes, songs, wav_bytes  # noqa: F401  (audio and songs are fixtures)

NAME = "uploads/alice/song1"


def run(songs, audio, name=NAME, generation="111", **kwargs):
    return handle_upload(UploadEvent("bucket", name, generation), songs, audio, **kwargs)


def test_valid_upload_is_accepted_and_deleted(songs, audio):
    audio.objects[NAME] = wav_bytes(30)
    assert run(songs, audio) is Outcome.ACCEPTED
    assert audio.deleted == [(NAME, "111")]
    # Ready is only ever set after the analysis writes every chunk (A5), so the skeleton leaves the record alone.
    assert songs.records[("alice", "song1")] == "processing"


def test_song_at_the_limit_passes_and_just_over_fails(songs, audio):
    audio.objects[NAME] = wav_bytes(245.2)
    assert run(songs, audio) is Outcome.ACCEPTED
    songs.records[("alice", "song1")] = "processing"
    audio.objects[NAME] = wav_bytes(245.3)
    assert run(songs, audio) is Outcome.REJECTED
    assert songs.records[("alice", "song1")] == "failed"
    assert audio.deleted[-1][0] == NAME


def test_over_length_m4a_is_rejected_from_its_header(songs, audio):
    audio.objects[NAME] = m4a_bytes(300)
    assert run(songs, audio) is Outcome.REJECTED
    assert songs.records[("alice", "song1")] == "failed"
    assert NAME not in audio.objects


@pytest.mark.parametrize("version", [0, 1])
def test_m4a_within_limit_is_accepted(songs, audio, version):
    audio.objects[NAME] = m4a_bytes(120, timescale=44100, version=version)
    assert run(songs, audio) is Outcome.ACCEPTED


def test_wrong_type_is_rejected_whatever_its_name(songs, audio):
    audio.objects[NAME] = b"%PDF-1.7 not audio at all" * 100
    assert run(songs, audio) is Outcome.REJECTED
    assert songs.records[("alice", "song1")] == "failed"
    assert audio.deleted == [(NAME, "111")]


def test_corrupt_wav_is_rejected(songs, audio):
    audio.objects[NAME] = b"RIFF\x00\x00\x00\x00WAVEjunk"
    assert run(songs, audio) is Outcome.REJECTED
    assert songs.records[("alice", "song1")] == "failed"


def test_empty_file_is_rejected_without_downloading(songs, audio):
    audio.objects[NAME] = b""
    assert run(songs, audio) is Outcome.REJECTED
    assert audio.downloads == 0
    assert songs.records[("alice", "song1")] == "failed"


def test_oversize_file_is_rejected_before_download(songs, audio):
    audio.objects[NAME] = wav_bytes(1)
    audio.reported_size = 150 * 1024 * 1024 + 1
    assert run(songs, audio) is Outcome.REJECTED
    assert audio.downloads == 0
    assert songs.records[("alice", "song1")] == "failed"
    assert audio.deleted == [(NAME, "111")]


def test_another_users_record_is_rejected_deleted_and_untouched(audio):
    # Mallory uploads to her own path, claiming Bob's song id. Only Bob has a record with that id.
    songs = FakeSongs({("bob", "song1"): "processing"})
    name = "uploads/mallory/song1"
    audio.objects[name] = wav_bytes(30)
    assert run(songs, audio, name=name) is Outcome.DISCARDED
    assert songs.records == {("bob", "song1"): "processing"}  # Bob's song is not touched, not even set Failed
    assert audio.deleted == [(name, "111")]
    assert audio.downloads == 0


def test_missing_record_is_discarded_and_deleted(audio):
    songs = FakeSongs()
    audio.objects[NAME] = wav_bytes(30)
    assert run(songs, audio) is Outcome.DISCARDED
    assert audio.deleted == [(NAME, "111")]


@pytest.mark.parametrize("status", ["ready", "failed"])
def test_upload_for_a_song_not_processing_is_deleted_and_status_kept(audio, status):
    songs = FakeSongs({("alice", "song1"): status})
    audio.objects[NAME] = b"not audio"
    assert run(songs, audio) is Outcome.DISCARDED
    assert songs.records[("alice", "song1")] == status
    assert audio.deleted == [(NAME, "111")]


def test_unexpected_error_sets_failed_and_still_deletes(songs, audio):
    audio.objects[NAME] = wav_bytes(30)

    def boom(path):
        raise RuntimeError("decoder crashed")

    assert run(songs, audio, probe=boom) is Outcome.FAILED
    assert songs.records[("alice", "song1")] == "failed"
    assert audio.deleted == [(NAME, "111")]


def test_error_in_the_analyze_hook_still_deletes(songs, audio):
    audio.objects[NAME] = wav_bytes(30)

    def analyze(path, uid, song_id):
        raise RuntimeError("model failed")

    assert run(songs, audio, analyze=analyze) is Outcome.FAILED
    assert songs.records[("alice", "song1")] == "failed"
    assert NAME not in audio.objects


def test_analyze_hook_gets_the_file_the_owner_and_the_song(songs, audio):
    audio.objects[NAME] = wav_bytes(5)
    seen = []

    def analyze(path, uid, song_id):
        with open(path, "rb") as f:
            seen.append((uid, song_id, len(f.read())))

    assert run(songs, audio, analyze=analyze) is Outcome.ACCEPTED
    assert seen == [("alice", "song1", len(wav_bytes(5)))]


def test_the_local_copy_is_removed(songs, audio, tmp_path, monkeypatch):
    monkeypatch.setenv("TMPDIR", str(tmp_path))
    import tempfile

    monkeypatch.setattr(tempfile, "tempdir", None)  # make tempfile re-read TMPDIR
    audio.objects[NAME] = wav_bytes(5)
    assert run(songs, audio) is Outcome.ACCEPTED
    assert list(tmp_path.iterdir()) == []


def test_failure_to_record_failed_still_deletes_and_surfaces_the_error(songs, audio):
    audio.objects[NAME] = b"not audio"
    songs.fail_on_mark = True
    with pytest.raises(RuntimeError, match="firestore unavailable"):
        run(songs, audio)
    assert audio.deleted == [(NAME, "111")]


def test_a_failed_delete_is_not_swallowed(songs, audio):
    audio.objects[NAME] = wav_bytes(5)
    audio.fail_delete = True
    with pytest.raises(RuntimeError, match="storage unavailable"):
        run(songs, audio)


def test_repeated_event_after_the_object_is_gone_does_nothing(songs):
    audio = FakeAudio()  # the first delivery already deleted it
    assert run(songs, audio) is Outcome.GONE
    assert songs.records[("alice", "song1")] == "processing"


def test_object_outside_uploads_is_left_alone(songs, audio):
    audio.objects["artwork/alice/song1"] = b"\xff\xd8\xff"
    assert run(songs, audio, name="artwork/alice/song1") is Outcome.IGNORED
    assert audio.deleted == []
    assert "artwork/alice/song1" in audio.objects


@pytest.mark.parametrize("name", ["uploads/alice", "uploads/alice/song1/extra", "uploads//song1", "uploads/"])
def test_malformed_upload_path_is_deleted_and_no_record_touched(songs, audio, name):
    audio.objects[name] = wav_bytes(5)
    assert run(songs, audio, name=name) is Outcome.DISCARDED
    assert audio.deleted == [(name, "111")]
    assert songs.records == {("alice", "song1"): "processing"}


def test_default_probe_reads_real_wav_length(tmp_path):
    from audio_check import probe_audio

    path = tmp_path / "a.wav"
    path.write_bytes(wav_bytes(12.5))
    info = probe_audio(str(path))
    assert info.kind == "wav" and info.seconds == pytest.approx(12.5)
