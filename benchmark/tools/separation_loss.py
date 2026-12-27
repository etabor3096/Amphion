"""What does separating the guitar cost? (#209) The guitar note stage (Basic Pitch, then `onsets.py`) on three inputs, each
scored against the references. An experiment only: the pipeline is not changed.

    python benchmark/tools/separation_loss.py --audio-dir benchmark/audio/trimmed --out benchmark/reports/<date>-separation-loss.md

* separated: the Demucs guitar part, which is what the pipeline uses.
* no drums or vocals: the bass, guitar, piano and "other" parts together, which is what the chord stage uses.
* full mix: the recording itself, not separated.

For a recording of a guitar alone, the full mix IS a clean guitar, so there the difference is what separation takes away.
The audio is private (OD-04). The separated parts live in a temporary folder that is deleted after each song (A3, RC-03).
"""
from __future__ import annotations

import argparse
import json
import sys
import tempfile
from importlib.metadata import version
from pathlib import Path

import soundfile as sf

BENCHMARK = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(BENCHMARK), str(BENCHMARK.parent / "pipeline")]

import score  # noqa: E402
from amphion_pipeline.audio import load_audio, sha256_file  # noqa: E402
from amphion_pipeline.notes import detect_notes  # noqa: E402
from amphion_pipeline.onsets import snap_part_to_onsets  # noqa: E402
from amphion_pipeline.separate import separate_parts  # noqa: E402

GUITAR_ALONE = ("la-jolla",)  # benchmark/README.md: the song is one guitar
INPUTS = ("separated", "no drums or vocals", "full mix")


def guitar_notes(path: Path) -> list[dict]:
    """The pipeline's own guitar note stage, as `run.py` calls it."""
    return snap_part_to_onsets(detect_notes(path, "guitar"), path)


def measure(audio_path: Path, reference: list[dict]) -> dict[str, score.NoteCounts]:
    audio = load_audio(audio_path)
    with tempfile.TemporaryDirectory(prefix="amphion-") as folder:
        stems, harmonic = separate_parts(audio.stereo, audio.sample_rate, Path(folder))
        paths = {"separated": stems["guitar"], "no drums or vocals": Path(folder) / "harmonic.wav", "full mix": Path(folder) / "mix.wav"}
        sf.write(paths["no drums or vocals"], harmonic, audio.sample_rate)
        sf.write(paths["full mix"], audio.mono, audio.sample_rate)
        return {name: score.score_notes(reference, guitar_notes(paths[name])) for name in INPUTS}


def render(rows: list[tuple[str, dict[str, score.NoteCounts]]]) -> str:
    versions = ", ".join(f"{name} {version(name)}" for name in ("demucs", "basic-pitch", "onnxruntime", "torch", "librosa"))
    lines = [
        "# Guitar notes with and without separation", "", f"- Versions: {versions}",
        "- The guitar note stage is the pipeline's own; only its input changes", "",
        "Each cell is precision / recall / **F-measure**.", "",
    ]
    cell = lambda c: f"{score.pct(c.precision)} / {score.pct(c.recall)} / **{score.pct(c.f_measure)}**"  # noqa: E731
    lines += score._table(["Song", *INPUTS], [[name, *(cell(counts[i]) for i in INPUTS)] for name, counts in rows], text_columns=1)
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--audio-dir", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    rows, groups = [], {}
    for song in json.loads((BENCHMARK / "manifest.json").read_text())["songs"]:
        if "guitar" not in song["instruments"]:
            continue
        audio_path = args.audio_dir / song["audioFile"]
        if sha256_file(audio_path) != song["audioSha256"]:
            sys.exit(f"{song['id']}: this is not the audio file in the manifest")
        reference = json.loads((BENCHMARK / song["reference"]).read_text())
        counts = measure(audio_path, reference["guitar"]["notes"])
        alone = song["id"] in GUITAR_ALONE
        rows.append((f"{song['title']} ({song['input']}{', guitar alone' if alone else ''})", counts))
        print(rows[-1][0], {name: score.pct(c.f_measure) for name, c in counts.items()}, flush=True)
        for group in ("all songs", "uploads" if song["input"] == "upload" else "mic recordings", *([] if alone else ["songs with other instruments"])):
            pooled = groups.setdefault(group, {name: score.NoteCounts() for name in INPUTS})
            for name in INPUTS:
                pooled[name].add(counts[name])
    rows += [(f"**All: {group}**", counts) for group, counts in groups.items()]
    args.out.write_text(render(rows))
    print(args.out)


if __name__ == "__main__":
    main()
