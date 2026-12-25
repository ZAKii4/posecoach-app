"""The committed Dart fixtures must match what the lab computes today."""

import json

import pytest

from eval.make_parity_fixtures import OUT, build


def assert_same(saved: object, fresh: object, where: str = "") -> None:
    """Same structure and values; floats to 1e-9 (macOS and Linux round cos and log differently)."""
    if isinstance(fresh, dict):
        assert isinstance(saved, dict) and saved.keys() == fresh.keys(), where
        for key in fresh:
            assert_same(saved[key], fresh[key], f"{where}/{key}")
    elif isinstance(fresh, list):
        assert isinstance(saved, list) and len(saved) == len(fresh), where
        for i, (old, new) in enumerate(zip(saved, fresh, strict=True)):
            assert_same(old, new, f"{where}/{i}")
    elif isinstance(fresh, float):
        assert saved == pytest.approx(fresh, rel=1e-9, abs=1e-9), where
    else:
        assert type(saved) is type(fresh) and saved == fresh, where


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
    assert_same(
        json.loads(CV_MODULES_OUT.read_text(encoding="utf-8")),
        json.loads(json.dumps(cv_module_cases(config))),
    )
    assert_same(
        json.loads(GUARD_OUT.read_text(encoding="utf-8")),
        json.loads(json.dumps(guard_cases(config))),
    )
