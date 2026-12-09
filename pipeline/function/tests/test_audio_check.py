"""Type sniffing and length reading for the RC-07 re-check."""
from __future__ import annotations

import shutil
import subprocess

import pytest

from audio_check import AudioInfo, Rejected, check_limits, probe_audio, sniff_kind

from fakes import m4a_bytes, wav_bytes


@pytest.mark.parametrize(
    "header, kind",
    [
        (b"RIFF\x00\x00\x00\x00WAVEfmt ", "wav"),
        (b"ID3\x04\x00\x00\x00\x00\x00\x00", "mp3"),
        (b"\xff\xfb\x90\x00" + b"\x00" * 12, "mp3"),
        (b"\x00\x00\x00\x20ftypM4A \x00\x00\x00\x00", "m4a"),
        (b"\x00\x00\x00\x20ftypisom\x00\x00\x02\x00", "m4a"),
    ],
)
def test_sniff_accepts_the_three_types(header, kind):
    assert sniff_kind(header) == kind


@pytest.mark.parametrize(
    "header",
    [b"", b"%PDF-1.7", b"RIFF\x00\x00\x00\x00AVI LIST", b"OggS\x00\x02", b"fLaC\x00\x00", b"\xff\xe0\x00\x00", b"\xff\xf9\x00\x00"],
)
def test_sniff_rejects_everything_else(header):
    assert sniff_kind(header) is None


def test_probe_raises_wrong_type_for_unknown_bytes(tmp_path):
    path = tmp_path / "x"
    path.write_bytes(b"hello world, definitely text")
    with pytest.raises(Rejected) as caught:
        probe_audio(str(path))
    assert caught.value.reason == "wrong-type"


def test_probe_m4a_without_a_movie_header_is_unreadable(tmp_path):
    path = tmp_path / "x"
    path.write_bytes(b"\x00\x00\x00\x14ftypM4A \x00\x00\x00\x00M4A ")
    with pytest.raises(Rejected) as caught:
        probe_audio(str(path))
    assert caught.value.reason == "unreadable"


def test_probe_zero_length_wav_is_unreadable(tmp_path):
    path = tmp_path / "x.wav"
    path.write_bytes(wav_bytes(0))
    with pytest.raises(Rejected) as caught:
        probe_audio(str(path))
    assert caught.value.reason == "unreadable"


def test_probe_m4a_length(tmp_path):
    path = tmp_path / "x.m4a"
    path.write_bytes(m4a_bytes(61.5, timescale=44100))
    assert probe_audio(str(path)) == AudioInfo("m4a", pytest.approx(61.5))


def test_limits():
    check_limits(150 * 1024 * 1024)
    check_limits(1000, AudioInfo("wav", 245.2))
    with pytest.raises(Rejected, match="too-large"):
        check_limits(150 * 1024 * 1024 + 1)
    with pytest.raises(Rejected, match="too-long"):
        check_limits(1000, AudioInfo("wav", 245.21))


@pytest.mark.skipif(shutil.which("ffmpeg") is None, reason="ffmpeg is not installed")
@pytest.mark.parametrize("codec, suffix, kind", [("libmp3lame", "mp3", "mp3"), ("aac", "m4a", "m4a")])
def test_probe_reads_real_encoder_output(tmp_path, codec, suffix, kind):
    path = tmp_path / f"song.{suffix}"
    subprocess.run(
        ["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=44100:duration=7", "-c:a", codec, str(path)],
        check=True,
    )
    info = probe_audio(str(path))
    assert info.kind == kind and info.seconds == pytest.approx(7, abs=0.2)
