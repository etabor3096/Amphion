"""Splitting an RC-20 document into Firestore chunks and joining it back (P4-03). No Google libraries."""
from __future__ import annotations

import copy
import json
import os

import pytest

from results import (
    BARS_PER_CHUNK,
    MAX_CHUNK_BYTES,
    SECONDS_PER_CHUNK,
    ChunkTooLarge,
    document_size,
    flagged_count,
    join,
    load_thresholds,
    split,
)

SAMPLE = os.path.join(os.path.dirname(__file__), "..", "..", "..", "ios", "Services", "Sample", "sample-song.json")


def sample() -> dict:
    with open(SAMPLE) as f:
        return json.load(f)


def dense_song(seconds: float = 245.0, bpm: float = 200.0, notes_per_beat: int = 4) -> dict:
    """Busier than any benchmark song: a 4:05 song at 200 bpm with 4 guitar notes and 2 bass notes on every beat."""
    beat = 60.0 / bpm
    beats = [round(i * beat, 3) for i in range(int(seconds / beat))]

    def note(part, i, t):
        return {"id": f"{part}-{i}", "startTime": t, "duration": beat / 2, "string": 3, "fret": 12, "pitch": 55,
                "confidence": 0.734, "edited": False}

    guitar = [note("g", i, round(t + k * beat / notes_per_beat, 4)) for i, t in enumerate(beats) for k in range(notes_per_beat)]
    bass = [note("b", i, round(t + k * beat / 2, 4)) for i, t in enumerate(beats) for k in range(2)]
    chords = [{"id": f"c-{i}", "startTime": t, "endTime": t + 4 * beat, "name": "C#m", "confidence": None, "edited": False}
              for i, t in enumerate(beats[::4])]
    return {
        "schemaVersion": 1, "audioSha256": "0" * 64, "duration": seconds, "key": "E minor", "bpm": bpm,
        "tuningOffsetCents": -3.0, "beatsPerBar": 4, "beats": beats, "downbeats": beats[::4], "chords": chords,
        "guitar": {"notes": guitar}, "bass": {"notes": bass},
    }


def test_joining_the_chunks_gives_back_the_same_document():
    for document in (sample(), dense_song()):
        chunks, record = split(document)
        assert join(record, chunks, document["audioSha256"]) == document


def test_every_part_has_the_same_bar_ranges():
    document = dense_song()
    chunks, record = split(document)
    n = record["chunkCount"]
    assert n == -(-len(document["downbeats"]) // BARS_PER_CHUNK)
    for i in range(n):
        ranges = {(chunks[f"{p}_{i}"]["startTime"], chunks[f"{p}_{i}"]["endTime"], chunks[f"{p}_{i}"]["firstBar"])
                  for p in ("guitar", "bass", "chords")}
        assert len(ranges) == 1
        assert chunks[f"chords_{i}"]["firstBar"] == i * BARS_PER_CHUNK
    assert chunks["chords_0"]["startTime"] == 0.0
    assert chunks[f"chords_{n - 1}"]["endTime"] == document["duration"]
    # A chunk starts on a downbeat and holds every note that starts in it.
    for i in range(1, n):
        assert chunks[f"chords_{i}"]["startTime"] == document["downbeats"][i * BARS_PER_CHUNK]
    for chunk_id, fields in chunks.items():
        for note in fields.get("notes", []):
            assert fields["startTime"] <= note["startTime"] < fields["endTime"]


def test_no_chunk_is_over_500_kb_even_for_a_dense_4_05_song():
    chunks, _ = split(dense_song())
    largest = max(document_size(chunk_id, fields) for chunk_id, fields in chunks.items())
    assert largest < MAX_CHUNK_BYTES
    assert largest < MAX_CHUNK_BYTES / 2  # with room to spare


def test_a_part_that_was_not_found_has_no_chunks_and_is_left_out_of_parts():
    document = sample()
    document["bass"] = None
    chunks, record = split(document)
    assert record["parts"] == ["guitar"]
    assert not [c for c in chunks if c.startswith("bass_")]
    assert join(record, chunks, document["audioSha256"])["bass"] is None


def test_a_song_with_no_bars_is_chunked_by_time():
    document = dense_song(seconds=95.0)
    document["downbeats"] = []
    document["beatsPerBar"] = None
    chunks, record = split(document)
    assert record["chunkCount"] == 4  # 0, 30, 60, 90 s
    assert [chunks[f"guitar_{i}"]["startTime"] for i in range(4)] == [0.0, SECONDS_PER_CHUNK, 2 * SECONDS_PER_CHUNK, 90.0]
    assert all(chunks[f"chords_{i}"]["firstBar"] is None for i in range(4))
    assert join(record, chunks, document["audioSha256"]) == document


def test_the_ready_record_has_the_details_and_counts_with_unknowns_kept():
    document = sample()
    document["key"] = None
    document["tuningOffsetCents"] = None
    _, record = split(document)
    assert record == {
        "status": "ready", "schemaVersion": 1, "key": None, "bpm": document["bpm"], "tuningOffsetCents": None,
        "beatsPerBar": document["beatsPerBar"], "chunkCount": 1, "parts": ["guitar", "bass"],
        "flaggedCount": flagged_count(document, load_thresholds()),
    }


def test_the_thresholds_come_from_the_pipeline_config():
    config_path = os.path.join(os.path.dirname(__file__), "..", "..", "confidence.json")
    with open(config_path) as f:
        config = json.load(f)
    assert load_thresholds() == {"note": config["noteThreshold"], "chord": config["chordThreshold"]}


def test_flagged_count_counts_notes_and_chords_below_their_thresholds():
    document = sample()
    thresholds = {"note": 0.5, "chord": 0.7}
    notes = document["guitar"]["notes"] + document["bass"]["notes"]
    for i, note in enumerate(notes):
        note["confidence"], note["edited"] = [0.2, 0.5, 0.9][i % 3], False
    for i, chord in enumerate(document["chords"]):
        chord["confidence"], chord["edited"] = [0.6, 0.7, None][i % 3], False
    low_notes = sum(1 for i in range(len(notes)) if i % 3 == 0)  # 0.5 is at the threshold, not below it
    low_chords = sum(1 for i in range(len(document["chords"])) if i % 3 == 0)  # a chord with no score is never flagged
    assert flagged_count(document, thresholds) == low_notes + low_chords
    assert split(document, thresholds)[1]["flaggedCount"] == low_notes + low_chords


def test_edited_notes_and_chords_are_never_counted_as_flagged():
    document = sample()
    for note in document["guitar"]["notes"] + document["bass"]["notes"]:
        note["confidence"], note["edited"] = 0.1, True
    for chord in document["chords"]:
        chord["confidence"], chord["edited"] = 0.1, True
    assert flagged_count(document, {"note": 0.5, "chord": 0.5}) == 0


def test_a_part_that_was_not_found_adds_no_flags():
    document = sample()
    document["bass"] = None
    document["chords"] = []
    for note in document["guitar"]["notes"]:
        note["confidence"], note["edited"] = 0.1, False
    assert flagged_count(document, {"note": 0.5, "chord": 0.5}) == len(document["guitar"]["notes"])


def test_an_oversized_chunk_fails_the_job_instead_of_being_written():
    document = dense_song(seconds=60.0, bpm=60.0)
    document["guitar"]["notes"] *= 60  # 60 times the notes in one minute
    with pytest.raises(ChunkTooLarge):
        split(document)


def test_split_does_not_change_the_document():
    document = sample()
    before = copy.deepcopy(document)
    split(document)
    assert document == before
