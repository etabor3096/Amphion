"""The watchdog that fails songs stuck in Processing (P4-04), using in-memory fakes."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone

from stuck_songs import STUCK_AFTER, ProcessingSong, sweep

from fakes import FakeAudio

NOW = datetime(2026, 12, 9, 12, 0, tzinfo=timezone.utc)


class FakeStuckSongs:
    """Records keyed by (uid, song id), each a status and the time it last changed."""

    def __init__(self, records: dict[tuple[str, str], tuple[str, datetime]]) -> None:
        self.records = dict(records)
        self.fail_on = set()

    def processing(self):
        return [
            ProcessingSong(uid, song_id, updated_at)
            for (uid, song_id), (status, updated_at) in self.records.items()
            if status == "processing"
        ]

    def mark_failed_if_unchanged(self, song):
        if (song.uid, song.song_id) in self.fail_on:
            raise RuntimeError("firestore unavailable")
        status, updated_at = self.records[(song.uid, song.song_id)]
        if status != "processing" or updated_at != song.updated_at:
            return False
        self.records[(song.uid, song.song_id)] = ("failed", NOW)
        return True


def ago(minutes: float) -> datetime:
    return NOW - timedelta(minutes=minutes)


def test_a_stuck_song_is_failed_and_its_leftover_upload_deleted():
    songs = FakeStuckSongs({("alice", "s1"): ("processing", ago(31))})
    audio = FakeAudio({"uploads/alice/s1": b"audio"})

    assert sweep(songs, audio, "bucket", NOW) == 1

    assert songs.records[("alice", "s1")][0] == "failed"
    assert audio.deleted == [("uploads/alice/s1", None)]
    assert "uploads/alice/s1" not in audio.objects


def test_a_song_still_within_its_time_is_left_alone():
    songs = FakeStuckSongs({("alice", "s1"): ("processing", ago(29))})
    audio = FakeAudio({"uploads/alice/s1": b"audio"})

    assert sweep(songs, audio, "bucket", NOW) == 0

    assert songs.records[("alice", "s1")][0] == "processing"
    assert audio.deleted == []


def test_the_limit_is_longer_than_the_function_can_run():
    assert STUCK_AFTER > timedelta(seconds=540)


def test_ready_and_failed_songs_are_never_touched():
    songs = FakeStuckSongs({("alice", "r"): ("ready", ago(600)), ("alice", "f"): ("failed", ago(600))})
    audio = FakeAudio()

    assert sweep(songs, audio, "bucket", NOW) == 0
    assert songs.records == {("alice", "r"): ("ready", ago(600)), ("alice", "f"): ("failed", ago(600))}
    assert audio.deleted == []


def test_a_song_retried_after_it_was_found_is_not_failed():
    songs = FakeStuckSongs({("alice", "s1"): ("processing", ago(45))})
    found = list(songs.processing())
    # The user taps Retry between the query and the update: the record changes.
    songs.records[("alice", "s1")] = ("processing", NOW)
    songs.processing = lambda: found

    assert sweep(songs, FakeAudio(), "bucket", NOW) == 0
    assert songs.records[("alice", "s1")] == ("processing", NOW)


def test_one_failing_record_does_not_stop_the_others():
    songs = FakeStuckSongs({("alice", "bad"): ("processing", ago(60)), ("bob", "ok"): ("processing", ago(60))})
    songs.fail_on.add(("alice", "bad"))
    audio = FakeAudio()

    assert sweep(songs, audio, "bucket", NOW) == 1
    assert songs.records[("bob", "ok")][0] == "failed"
    assert audio.deleted == [("uploads/bob/ok", None)]


def test_a_failed_delete_still_leaves_the_song_failed():
    songs = FakeStuckSongs({("alice", "s1"): ("processing", ago(60))})
    audio = FakeAudio()
    audio.fail_delete = True

    sweep(songs, audio, "bucket", NOW)

    assert songs.records[("alice", "s1")][0] == "failed"
