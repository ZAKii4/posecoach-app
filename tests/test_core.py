"""Tests for posecoach.core."""

import json
from pathlib import Path

import pytest

from posecoach.core import load_thresholds


def write_json(folder: Path, content: dict) -> Path:
    path = folder / "thresholds.json"
    path.write_text(json.dumps(content), encoding="utf-8")
    return path


def test_valid_file_is_returned_unchanged(tmp_path: Path) -> None:
    content = {"version": 1, "visibility_min": 0.5, "squat": {"angle_up": 160}}
    assert load_thresholds(write_json(tmp_path, content)) == content


@pytest.mark.parametrize("missing", ["version", "visibility_min"])
def test_missing_key_raises_and_names_it(tmp_path: Path, missing: str) -> None:
    content = {"version": 1, "visibility_min": 0.5}
    del content[missing]
    with pytest.raises(ValueError, match=missing):
        load_thresholds(write_json(tmp_path, content))


@pytest.mark.parametrize("bad_value", [-0.1, 1.5])
def test_visibility_out_of_range_raises(tmp_path: Path, bad_value: float) -> None:
    content = {"version": 1, "visibility_min": bad_value}
    with pytest.raises(ValueError, match="visibility_min"):
        load_thresholds(write_json(tmp_path, content))


@pytest.mark.parametrize("limit", [0.0, 1.0])
def test_visibility_limits_are_accepted(tmp_path: Path, limit: float) -> None:
    content = {"version": 1, "visibility_min": limit}
    assert load_thresholds(write_json(tmp_path, content))["visibility_min"] == limit
