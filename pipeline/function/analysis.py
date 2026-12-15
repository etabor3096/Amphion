"""The analysis step of the upload function (P4-02): the P1 pipeline, run on the uploaded audio inside the job.

`handler.handle_upload` calls the hook returned by `pipeline_analyze` after the upload has passed its checks, with the path of
the job's local copy. The hook runs `amphion_pipeline.run.analyze`, which is the same code the command line runs
(`python -m amphion_pipeline`), so a song gives the same RC-20 document in both places.

What stays in the job (RC-03, A3): the separated guitar and bass parts are written only under the job's own temporary folder
(the folder that holds the downloaded audio), and that folder is deleted when the job ends, on every path. The only thing
handed on is the RC-20 document, to `Results.save`: `results.FirestoreResults` writes it as chunks and sets the song Ready
(P4-03). `LoggedResults` only logs a summary (counts and Unknowns, never notes or audio), for tests and local runs.
"""
from __future__ import annotations

import logging
import os
from typing import Callable, Protocol

log = logging.getLogger("amphion.analysis")

Run = Callable[..., dict]


class Results(Protocol):
    def save(self, uid: str, song_id: str, document: dict) -> None:
        """Keep the finished RC-20 document for this song (`results.FirestoreResults`: chunks first, then Ready)."""


def summary(document: dict) -> dict:
    """What a log line may say about a result: counts and which details are Unknown. No notes and nothing from the audio."""

    def notes(part: dict | None) -> int | str:
        return "not found" if part is None else len(part["notes"])

    return {
        "guitar": notes(document["guitar"]),
        "bass": notes(document["bass"]),
        "chords": len(document["chords"]),
        "key": document["key"] if document["key"] is not None else "Unknown",
        "bpm": document["bpm"] if document["bpm"] is not None else "Unknown",
        "tuningOffsetCents": document["tuningOffsetCents"] if document["tuningOffsetCents"] is not None else "Unknown",
    }


class LoggedResults:
    """Logs the summary only. Nothing is stored and the song stays Processing (tests and local runs)."""

    def save(self, uid: str, song_id: str, document: dict) -> None:
        log.info("song %s analyzed: %s", song_id, summary(document))


def _pipeline_run(audio_path: str, *, tmp_root: str, timings: dict) -> dict:
    # Imported here, not at the top: the watchdog is deployed from the same folder without the analysis stack, and the
    # unit tests replace this with a fake.
    from amphion_pipeline.run import analyze

    return analyze(audio_path, tmp_root=tmp_root, timings=timings)


def pipeline_analyze(results: Results, run: Run = _pipeline_run) -> Callable[[str, str, str], None]:
    """The `analyze` hook for `handle_upload`. Any error in the pipeline raises, and the handler then marks the song Failed
    (RC-09: never a partial tab)."""

    def analyze(audio_path: str, uid: str, song_id: str) -> None:
        timings: dict[str, float] = {}
        # tmp_root is the job's own temporary folder, so the separated parts are inside it and go when it goes.
        document = run(audio_path, tmp_root=os.path.dirname(audio_path), timings=timings)
        log.info("song %s pipeline took %.1f s", song_id, timings.get("total", 0.0))
        results.save(uid, song_id, document)

    return analyze
