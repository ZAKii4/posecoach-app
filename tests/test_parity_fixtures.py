"""The committed Dart fixtures must match what the lab computes today."""

import json

import pytest

from eval.make_parity_fixtures import OUT, build


def test_parity_fixtures_are_up_to_date() -> None:
    saved = json.loads(OUT.read_text(encoding="utf-8"))["scenarios"]
    fresh = json.loads(json.dumps(build()))["scenarios"]
    assert saved.keys() == fresh.keys()
    for name, scenario in fresh.items():
        for key in ("reps", "fall"):
            assert saved[name]["expected"][key] == scenario["expected"][key], name
        for old, new in zip(
            saved[name]["expected"]["features"], scenario["expected"]["features"], strict=True
        ):
            for group in new or {}:
                assert old[group] == pytest.approx(new[group]), name


def test_cv_module_fixtures_are_up_to_date() -> None:
    from pathlib import Path

    from eval.make_parity_fixtures import CV_MODULES_OUT, GUARD_OUT, cv_module_cases, guard_cases
    from posecoach.core import load_thresholds

    config = load_thresholds(Path("config/thresholds.json"))
    assert json.loads(CV_MODULES_OUT.read_text(encoding="utf-8")) == json.loads(
        json.dumps(cv_module_cases(config))
    )
    assert json.loads(GUARD_OUT.read_text(encoding="utf-8")) == json.loads(
        json.dumps(guard_cases(config))
    )
