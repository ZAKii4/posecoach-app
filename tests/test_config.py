"""Sanity checks on the thresholds shared by Python and Dart."""

import json
from pathlib import Path
from typing import Any

import pytest

THRESHOLDS_PATH = Path(__file__).resolve().parents[1] / "config" / "thresholds.json"

EXPECTED_SECTIONS = {
    "quality",
    "kalman",
    "squat",
    "dips",
    "jump_squat",
    "fatigue",
    "fall",
    "recognition",
}


@pytest.fixture(scope="module")
def thresholds() -> dict[str, Any]:
    return json.loads(THRESHOLDS_PATH.read_text(encoding="utf-8"))


def test_expected_sections_exist(thresholds: dict[str, Any]) -> None:
    assert EXPECTED_SECTIONS <= thresholds.keys()


def test_visibility_min_is_a_probability(thresholds: dict[str, Any]) -> None:
    assert 0.0 <= thresholds["visibility_min"] <= 1.0


@pytest.mark.parametrize("exercise", ["squat", "dips", "jump_squat"])
def test_hysteresis_down_below_up(thresholds: dict[str, Any], exercise: str) -> None:
    assert thresholds[exercise]["angle_down"] < thresholds[exercise]["angle_up"]


@pytest.mark.parametrize(
    ("section", "key", "start_value"),
    [
        # Values stated in the requirements or design documents, outside the §3.4 JSON block.
        ("reps", "hysteresis_margin", 10),
        ("reps", "min_rep_s", 0.4),
        ("reps", "max_gap_s", 1.0),
        ("reps", "partial_extension_ratio", 0.7),
        ("reps", "top_hold_s", 1.5),
        ("reps", "median_window", 3),
        ("moving_average", "window", 5),
        ("quality", "every_n_frames", 5),
        ("form", "max_invisible_ratio", 0.30),
        ("recognition", "confidence_min", 0.6),
        ("recognition", "hold_s", 1.0),
        ("fall", "impact_window_s", 1.0),
        ("fall", "lost_skeleton_extra_s", 5),
        ("fall", "bbox_aspect_min", 1.0),
        ("fall", "gap_factor", 2.0),
        ("jump_squat", "ground_ratio", 0.5),
    ],
)
def test_documented_threshold_is_in_the_file(
    thresholds: dict[str, Any], section: str, key: str, start_value: float
) -> None:
    assert thresholds[section][key] == start_value


def test_framing_describes_each_exercise_and_view(thresholds: dict[str, Any]) -> None:
    from posecoach.quality import JOINTS

    framing = thresholds["framing"]
    for exercise in ("squat", "dips", "jump_squat"):
        for view, sides in framing["sides"].items():
            names = framing["joints"][exercise][view]
            assert sides in (1, 2) and names and set(names) <= JOINTS.keys()
