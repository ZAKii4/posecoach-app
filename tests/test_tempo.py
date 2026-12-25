"""Tests for lab/posecoach/tempo.py: phases and range of one repetition."""

from pathlib import Path

import pytest

from posecoach.core import load_thresholds
from posecoach.features import Features
from posecoach.reps import RepEvent
from posecoach.tempo import rep_tempo

ROOT = Path(__file__).resolve().parents[1]
CONFIG = load_thresholds(ROOT / "config" / "thresholds.json")


def event(angles: list[float | None], step_s: float = 0.1, joint: str = "knee") -> RepEvent:
    """One sample per angle, step_s apart; the angle is put on both sides."""
    features = tuple(
        Features(
            round(i * step_s * 1e6),
            {} if a is None else {f"{joint}_l": a, f"{joint}_r": a},
            {},
            {},
        )
        for i, a in enumerate(angles)
    )
    return RepEvent(1, features[0].t, features[-1].t, True, (), features)


def test_worked_example() -> None:
    # 170 -> 80 in 1.6 s, 4 samples at 80..84 (0.3 s within 5 deg), back to 170 in 0.8 s.
    down = [170 - 90 * i / 16 for i in range(16)]  # 0.0 .. 1.5 s, above 85
    bottom = [80.0, 82.0, 84.0, 83.0]  # 1.6 .. 1.9 s
    up = [80 + 90 * i / 8 for i in range(1, 9)]  # 2.0 .. 2.7 s, ends at 170
    t = rep_tempo(event(down + bottom + up), "squat", CONFIG)
    assert t.min_angle == pytest.approx(80.0)
    assert t.range_deg == pytest.approx(90.0)
    assert t.descent_s == pytest.approx(1.6)
    assert t.bottom_s == pytest.approx(0.3)
    # Last bottom sample at 1.9 s; 90.0 at 2.0 s is outside the band; the top is at 2.7 s.
    assert t.ascent_s == pytest.approx(0.8)
    assert t.descent_s + t.bottom_s + t.ascent_s == pytest.approx(2.7)


def test_phases_add_up_to_the_time_between_the_two_tops() -> None:
    angles = [175, 160, 120, 95, 92, 94, 120, 150, 172]
    t = rep_tempo(event(angles), "squat", CONFIG)
    assert t.descent_s + t.bottom_s + t.ascent_s == pytest.approx(0.8)
    assert t.range_deg == pytest.approx(175 - 92)


def test_invisible_frames_are_skipped_not_invented() -> None:
    full = rep_tempo(event([170, 130, 90, 130, 170]), "squat", CONFIG)
    gaps = rep_tempo(event([170, None, 130, 90, None, 130, 170], step_s=0.1), "squat", CONFIG)
    assert full.range_deg == pytest.approx(gaps.range_deg)
    assert gaps.descent_s == pytest.approx(0.3)


def test_dips_use_the_elbow_and_jump_squat_the_knee() -> None:
    assert rep_tempo(event([170, 90, 170], joint="elbow"), "dips", CONFIG).range_deg == 80
    assert rep_tempo(event([170, 90, 170]), "jump_squat", CONFIG).range_deg == 80
    assert rep_tempo(event([170, 90, 170]), "dips", CONFIG) is None  # no elbow angle


def test_not_enough_samples_or_unknown_exercise_give_none() -> None:
    assert rep_tempo(event([170]), "squat", CONFIG) is None
    assert rep_tempo(event([None, None]), "squat", CONFIG) is None
    assert rep_tempo(event([170, 90, 170]), "lunge", CONFIG) is None


def test_a_flat_curve_has_no_range() -> None:
    t = rep_tempo(event([120, 120, 120]), "squat", CONFIG)
    assert t.range_deg == 0 and t.descent_s == 0 and t.ascent_s == 0
    assert t.bottom_s == pytest.approx(0.2)
