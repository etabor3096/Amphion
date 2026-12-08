"""Makes the Debug-only sample song: an original riff, synthesized here, and its tab in RC-20 form.

Run on macOS from the repo root (needs numpy and `afconvert`):

    python3 ios/tools/make_sample_song.py ios/Services/Sample

No outside audio is used. The tab is written from the same score as the audio, so it is exact: it is for building and
checking the Song screen and playback without the cloud, not for judging how accurate Amphion is.
`ios/AmphionTests/Fixtures/cli-output.json` is separate: the real pipeline's output for an earlier mix of this riff.
"""

import hashlib
import json
import pathlib
import subprocess
import sys
import tempfile
import wave

import numpy as np

SR = 44100
BPM = 96
BEAT = 60 / BPM
LEAD = 0.25
rng = np.random.default_rng(7)

GUITAR_OPEN = {1: 64, 2: 59, 3: 55, 4: 50, 5: 45, 6: 40}
BASS_OPEN = {1: 43, 2: 38, 3: 33, 4: 28}

# Each bar: chord name, eight eighth-note (string, fret) pairs for guitar, four quarter-note pairs for bass.
G = ("G", [(6, 3), (4, 0), (3, 0), (2, 0), (1, 3), (2, 0), (3, 0), (4, 0)], [(4, 3), (4, 3), (2, 0), (4, 3)])
EM = ("Em", [(6, 0), (5, 2), (4, 2), (3, 0), (1, 0), (3, 0), (4, 2), (5, 2)], [(4, 0), (4, 0), (3, 2), (4, 0)])
C = ("C", [(5, 3), (4, 2), (3, 0), (2, 1), (1, 0), (2, 1), (3, 0), (4, 2)], [(3, 3), (3, 3), (1, 0), (3, 3)])
D = ("D", [(4, 0), (3, 2), (2, 3), (1, 2), (2, 3), (3, 2), (2, 3), (1, 2)], [(2, 0), (2, 0), (1, 2), (2, 0)])
BARS = [G, EM, C, D] * 2
# The last chord is strummed, so the tab has notes stacked in one column.
STRUM = [(6, 3), (5, 2), (4, 0), (3, 0), (2, 0), (1, 3)]
# Notes marked as unsure, so the "?" marker has something to show: (bar, eighth).
UNSURE = {(1, 4), (4, 7), (6, 2)}


def pluck(midi, dur, gain, damp):
    f = 440 * 2 ** ((midi - 69) / 12)
    n = int(SR / f - 0.5)
    frac = SR / f - 0.5 - n
    total = int(dur * SR)
    burst = rng.uniform(-1, 1, n)
    burst = (burst + np.roll(burst, 1)) / 2
    out = np.zeros(total)
    out[:n] = burst[:total]
    for i in range(n, total):
        a = out[i - n]
        b = out[i - n - 1] if i >= n + 1 else 0
        c = out[i - n - 2] if i >= n + 2 else 0
        out[i] = damp * 0.5 * (((1 - frac) * a + frac * b) + ((1 - frac) * b + frac * c))
    fade = int(0.01 * SR)
    out[-fade:] *= np.linspace(1, 0, fade)
    return out * gain


def kick():
    t = np.arange(int(0.15 * SR)) / SR
    return 0.5 * np.sin(2 * np.pi * (50 + 60 * np.exp(-t * 40)) * t) * np.exp(-t * 28)


def hat():
    t = np.arange(int(0.04 * SR)) / SR
    return 0.07 * np.diff(rng.uniform(-1, 1, len(t)), prepend=0) * np.exp(-t * 120)


def main(out_dir):
    out_dir = pathlib.Path(out_dir)
    end_of_bars = LEAD + len(BARS) * 4 * BEAT
    total = int((end_of_bars + 2.0) * SR)
    mix = np.zeros(total)
    guitar, bass, chords, beats = [], [], [], []

    def add(signal, at):
        i = int(round(at * SR))
        j = min(total, i + len(signal))
        mix[i:j] += signal[: j - i]

    def note(notes, name, opens, position, start, length, confidence=0.9):
        string, fret = position
        pitch = opens[string] + fret
        notes.append(
            {
                "id": f"{name}-{len(notes)}",
                "startTime": round(start, 3),
                "duration": round(length, 3),
                "string": string,
                "fret": fret,
                "pitch": pitch,
                "confidence": confidence,
                "edited": False,
            }
        )
        return pitch

    for number, (chord, arpeggio, roots) in enumerate(BARS):
        start = LEAD + number * 4 * BEAT
        chords.append((chord, start))
        for k, position in enumerate(arpeggio):
            at = start + k * BEAT / 2
            confidence = 0.35 if (number, k) in UNSURE else 0.9
            pitch = note(guitar, "guitar", GUITAR_OPEN, position, at, BEAT / 2, confidence)
            add(pluck(pitch, BEAT * 0.95, 0.30, 0.996), at)
        for k, position in enumerate(roots):
            at = start + k * BEAT
            pitch = note(bass, "bass", BASS_OPEN, position, at, BEAT * 0.9)
            add(pluck(pitch, BEAT * 0.9, 0.55, 0.999), at)
        for k in range(4):
            beats.append(start + k * BEAT)
            add(kick() * (1.0 if k == 0 else 0.55), start + k * BEAT)
            add(hat(), start + k * BEAT)
            add(hat() * 0.6, start + (k + 0.5) * BEAT)

    chords.append(("G", end_of_bars))
    beats.append(end_of_bars)
    for position in sorted(STRUM, key=lambda p: GUITAR_OPEN[p[0]] + p[1]):
        pitch = note(guitar, "guitar", GUITAR_OPEN, position, end_of_bars, 1.5)
        add(pluck(pitch, 1.7, 0.18, 0.998), end_of_bars)
    pitch = note(bass, "bass", BASS_OPEN, (4, 3), end_of_bars, 1.5)
    add(pluck(pitch, 1.7, 0.5, 0.999), end_of_bars)
    add(kick(), end_of_bars)

    mix = mix / np.max(np.abs(mix)) * 0.85
    audio = out_dir / "sample-song.m4a"
    with tempfile.TemporaryDirectory() as scratch:
        wav = pathlib.Path(scratch) / "riff.wav"
        with wave.open(str(wav), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes((mix * 32767).astype(np.int16).tobytes())
        subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "-b", "64000", str(wav), str(audio)], check=True)

    duration = round(total / SR, 3)
    ends = [start for _, start in chords[1:]] + [duration]
    tab = {
        "schemaVersion": 1,
        "audioSha256": hashlib.sha256(audio.read_bytes()).hexdigest(),
        "duration": duration,
        "key": "G major",
        "bpm": BPM,
        "tuningOffsetCents": 0,
        "beatsPerBar": 4,
        "beats": [round(b, 3) for b in beats],
        "downbeats": [round(b, 3) for b in beats[::4]],
        "chords": [
            {
                "id": f"chord-{i}",
                "startTime": round(start, 3),
                "endTime": round(end, 3),
                "name": name,
                "confidence": None,
                "edited": False,
            }
            for i, ((name, start), end) in enumerate(zip(chords, ends))
        ],
        "guitar": {"notes": guitar},
        "bass": {"notes": bass},
    }
    (out_dir / "sample-song.json").write_text(json.dumps(tab, indent=1) + "\n")
    print(f"{duration} s, {len(guitar)} guitar notes, {len(bass)} bass notes")


if __name__ == "__main__":
    main(sys.argv[1])
