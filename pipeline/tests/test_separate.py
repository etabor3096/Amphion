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


@pytest.mark.parametrize("message, retried", [("MPS backend out of memory", True), ("something else", False)])
def test_a_gpu_out_of_memory_is_retried_on_the_cpu(message, retried, monkeypatch):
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
    monkeypatch.setenv("AMPHION_DEVICE", "mps")
    wav, model = torch.zeros(2, 10), torch.nn.Identity()
    if retried:
        assert separate._run_model(model, wav).shape == (2, 10)
        assert used == ["mps", "cpu"]
    else:
        with pytest.raises(RuntimeError, match="something else"):
            separate._run_model(model, wav)
