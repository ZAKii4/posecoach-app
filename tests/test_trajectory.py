"""Tests for lab/posecoach/trajectory.py: shoulder and hip paths of one repetition."""

import pytest

from posecoach.features import Features
from posecoach.reps import RepEvent
from posecoach.trajectory import rep_paths


def event(rows: list[dict[str, float | None]]) -> RepEvent:
    features = tuple(Features(i * 100_000, {}, {}, m) for i, m in enumerate(rows))
    return RepEvent(1, 0, features[-1].t, True, (), features)


def row(sx: float, sy: float, hx: float = 0.0, hy: float = 0.0) -> dict[str, float | None]:
    """Ankle centre at (1, 3) torso lengths; shoulder and hip given relative to it."""
    return {
        "ankle_x": 1.0,
        "ankle_y": 3.0,
        "shoulder_x": 1.0 + sx,
        "shoulder_y": 3.0 + sy,
        "hip_x": 1.0 + hx,
        "hip_y": 3.0 + hy,
    }


def test_worked_example_shoulders_go_down_0_9_and_forward_0_18() -> None:
    rows = [row(0.0, -2.0), row(0.09, -1.55), row(0.18, -1.1), row(0.09, -1.55), row(0.0, -2.0)]
    shoulder = rep_paths(event(rows)).shoulder
    assert shoulder.horizontal == pytest.approx(0.18)
    assert shoulder.vertical == pytest.approx(0.9)
    assert shoulder.ratio == pytest.approx(0.2)
    assert shoulder.points[2] == pytest.approx((0.18, -1.1))


def test_a_vertical_path_has_ratio_zero() -> None:
    rows = [row(0.1, -2.0, 0.0, -1.0), row(0.1, -1.0, -0.3, -0.5), row(0.1, -2.0, 0.0, -1.0)]
    paths = rep_paths(event(rows))
    assert paths.shoulder.ratio == pytest.approx(0.0)
    assert paths.hip.horizontal == pytest.approx(0.3)  # hips go back when sitting


def test_frames_without_the_ankles_or_the_point_are_skipped() -> None:
    hidden = row(0.5, -1.5)
    hidden["ankle_x"] = None
    rows = [row(0.0, -2.0), hidden, row(0.1, -1.0), row(0.0, -2.0)]
    shoulder = rep_paths(event(rows)).shoulder
    assert len(shoulder.points) == 3
    assert shoulder.horizontal == pytest.approx(0.1)


def test_fewer_than_two_points_or_no_descent_gives_none() -> None:
    assert rep_paths(event([row(0.0, -2.0)])).shoulder is None
    flat = rep_paths(event([row(0.0, -2.0), row(0.1, -2.0)])).shoulder
    assert flat.ratio is None and flat.horizontal == pytest.approx(0.1)
