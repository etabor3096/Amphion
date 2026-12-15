"""The low-confidence thresholds live in one config file (P6-01, OQ-01), and the app's copy must match it."""
import json
import re
from pathlib import Path

PIPELINE = Path(__file__).resolve().parents[1]
CONFIG = PIPELINE / "confidence.json"
SWIFT = PIPELINE.parent / "ios" / "Models" / "NoteEdits.swift"


def _config() -> dict:
    return json.loads(CONFIG.read_text())


def _swift_constant(name: str) -> float:
    found = re.findall(rf"static let {name} = ([0-9.]+)", SWIFT.read_text())
    assert len(found) == 1, f"expected one `static let {name} = <number>` in {SWIFT}"
    return float(found[0])


def test_both_thresholds_are_in_the_config_between_0_and_1():
    config = _config()
    for key in ("noteThreshold", "chordThreshold"):
        assert isinstance(config[key], (int, float)) and 0 < config[key] < 1, key


def test_the_app_uses_the_same_thresholds_as_the_config():
    config = _config()
    assert _swift_constant("note") == config["noteThreshold"], "update ios/Models/NoteEdits.swift to match confidence.json"
    assert _swift_constant("chord") == config["chordThreshold"], "update ios/Models/NoteEdits.swift to match confidence.json"
