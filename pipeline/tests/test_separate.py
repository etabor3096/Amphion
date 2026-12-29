import pytest
import soundfile as sf


def test_only_the_guitar_and_bass_parts_are_written(stems, audio):
    assert set(stems) == {"guitar", "bass"}
    assert sorted(p.name for p in stems["guitar"].parent.iterdir()) == ["bass.wav", "guitar.wav"]  # no other part (RC-03)
    for path in stems.values():
        info = sf.info(path)
        assert info.samplerate == audio.sample_rate and info.channels == 2
        assert info.frames == audio.stereo.shape[1]  # same length as the input, so song time is unchanged (RC-18)


def test_the_device_can_be_chosen_and_falls_back_to_the_cpu(monkeypatch):
    import torch

    from amphion_pipeline import separate

    monkeypatch.setattr(torch.cuda, "is_available", lambda: False)
    monkeypatch.setattr(torch.backends.mps, "is_available", lambda: False)
    monkeypatch.delenv("AMPHION_DEVICE", raising=False)
    assert separate.pick_device() == "cpu"  # Cloud Run
    monkeypatch.setattr(torch.cuda, "is_available", lambda: True)
    assert separate.pick_device() == "cuda"
    monkeypatch.setenv("AMPHION_DEVICE", "cpu")
    assert separate.pick_device() == "cpu"


@pytest.mark.parametrize("device, message, retried", [
    ("mps", "MPS backend out of memory", True), ("mps", "something else", False),
    ("mlx", "[METAL] Command buffer execution failed: Insufficient Memory", True), ("mlx", "something else", False),
    ("mlx", "[METAL] Command buffer execution failed: Caused GPU Timeout Error (00000002:kIOGPUCommandBufferCallbackErrorTimeout).", True),
])
def test_a_gpu_failure_is_retried_on_the_cpu(device, message, retried, monkeypatch):
    import torch

    from amphion_pipeline import separate

    used = []

    def fake(model, wav, device, **_):
        used.append(device)
        if device != "cpu":
            raise RuntimeError(message)
        return wav

    monkeypatch.setattr(separate, "apply_model", fake)
    monkeypatch.setattr(torch.mps, "empty_cache", lambda: None)
    monkeypatch.setenv("AMPHION_DEVICE", device)
    monkeypatch.setattr(separate, "_run_mlx", lambda sources, wav: fake(None, wav, "mlx"))
    wav, model = torch.zeros(2, 10), torch.nn.Identity()
    model.sources = []
    if retried:
        assert separate._run_model(model, wav).shape == (2, 10)
        assert used == [device, "cpu"]
    else:
        with pytest.raises(RuntimeError, match="something else"):
            separate._run_model(model, wav)


def test_a_mac_uses_demucs_mlx_when_it_is_installed(monkeypatch):
    import torch

    from amphion_pipeline import separate

    monkeypatch.delenv("AMPHION_DEVICE", raising=False)
    monkeypatch.setattr(torch.cuda, "is_available", lambda: False)
    monkeypatch.setattr(torch.backends.mps, "is_available", lambda: True)
    monkeypatch.setattr(separate.importlib.util, "find_spec", lambda name: None)
    assert separate.pick_device() == "mps"
    monkeypatch.setattr(separate.importlib.util, "find_spec", lambda name: object())
    assert separate.pick_device() == "mlx"


def test_demucs_mlx_separates_the_same_parts(audio):
    pytest.importorskip("demucs_mlx")  # Apple only
    import torch

    from amphion_pipeline import separate

    model = separate._model()
    wav = torch.from_numpy(audio.stereo).float()
    wav = (wav - wav.mean()) / wav.std()
    expected = separate.apply_model(model, wav[None], device="cpu", shifts=0, split=True, overlap=0.25)[0]
    found = separate._run_mlx(model.sources, wav)
    assert found.shape == expected.shape
    for name in ("guitar", "bass"):  # compared with the mix: this clip has next to no bass, so its bass part is mostly rounding
        i = model.sources.index(name)
        assert (found[i] - expected[i]).pow(2).sum() < 1e-5 * wav.pow(2).sum(), name  # 50 dB below the mix
