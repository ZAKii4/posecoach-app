"""A5: centre of mass (Winter segments), balance over the feet, left/right symmetry."""

import math
from pathlib import Path

import pytest

from posecoach.biomech import (
    SEGMENTS,
    base_ratio,
    centre_of_mass,
    knee_difference,
    tilt_deg,
)
from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.features import Features

CONFIG = load_thresholds(Path(__file__).parents[1] / "config/thresholds.json")
W, H = 400, 400


def body(points: dict[int, tuple[float, float]], hidden: tuple[int, ...] = ()) -> PoseFrame:
    landmarks = []
    for i in range(33):
        x, y = points.get(i, (200.0, 200.0))
        landmarks.append(Landmark(x / W, y / H, 0.0, 0.1 if i in hidden else 0.9))
    return PoseFrame(0, tuple(landmarks), W, H)


def standing() -> dict[int, tuple[float, float]]:
    """Symmetric front view: every segment vertical, centred on x = 200."""
    pts = {7: (190, 40), 8: (210, 40)}
    for side, dx in ((0, -20), (1, 20)):
        x = 200 + dx
        pts[11 + side] = (x, 80)  # shoulder
        pts[13 + side] = (x, 140)  # elbow
        pts[15 + side] = (x, 190)  # wrist
        pts[19 + side] = (x, 210)  # index
        pts[23 + side] = (x, 200)  # hip
        pts[25 + side] = (x, 290)  # knee
        pts[27 + side] = (x, 380)  # ankle
        pts[29 + side] = (x - 10, 385)  # heel
        pts[31 + side] = (x + 30, 390)  # foot index
    return pts


def test_the_mass_fractions_add_up_to_one() -> None:
    masses = CONFIG["biomech"]["segments"]
    total = masses["head"][0] + masses["trunk"][0]
    total += 2 * sum(masses[s][0] for s in ("upper_arm", "forearm", "hand", "thigh", "leg", "foot"))
    assert total == pytest.approx(1.0)
    assert {s[0] for s in SEGMENTS} == set(masses)


def test_a_symmetric_body_has_its_centre_of_mass_on_the_axis() -> None:
    com = centre_of_mass(body(standing()), CONFIG)
    assert com is not None
    # Only the feet are off the axis: each foot centre is 0.5 x 30 px in front of its ankle.
    assert com[0] == pytest.approx(200 + 2 * 0.0145 * 15)
    # Worked example of the fiche: trunk 0.497 at its middle (y = 140) dominates.
    assert 140 < com[1] < 260


def test_a_hidden_joint_gives_no_centre_of_mass() -> None:
    assert centre_of_mass(body(standing(), hidden=(26,)), CONFIG) is None


def test_moving_one_segment_moves_the_centre_by_its_mass_fraction() -> None:
    pts = standing()
    before = centre_of_mass(body(pts), CONFIG)
    pts[7], pts[8] = (230, 40), (250, 40)  # head 40 px to the right
    after = centre_of_mass(body(pts), CONFIG)
    assert after[0] - before[0] == pytest.approx(0.081 * 40)


def test_base_ratio_is_zero_in_the_middle_and_one_on_the_edge() -> None:
    pts = standing()
    frame = body(pts)
    lo = min(pts[i][0] for i in (29, 30, 31, 32))
    hi = max(pts[i][0] for i in (29, 30, 31, 32))
    mid = (lo + hi) / 2
    assert base_ratio(frame, (mid, 0.0), CONFIG["visibility_min"]) == pytest.approx(0.0)
    assert base_ratio(frame, (hi, 0.0), CONFIG["visibility_min"]) == pytest.approx(1.0)
    assert base_ratio(frame, (lo - (hi - lo) / 2, 0.0), CONFIG["visibility_min"]) == pytest.approx(
        -2.0
    )
    assert base_ratio(body(pts, hidden=(31,)), (mid, 0.0), CONFIG["visibility_min"]) is None


def test_tilt_is_signed_and_zero_when_level() -> None:
    pts = standing()
    assert tilt_deg(body(pts), 23, 24, CONFIG["visibility_min"]) == pytest.approx(0.0)
    pts[24] = (220, 200 + 40 * math.tan(math.radians(10)))  # right hip lower by 10 degrees
    assert tilt_deg(body(pts), 23, 24, CONFIG["visibility_min"]) == pytest.approx(10.0)
    assert tilt_deg(body(pts, hidden=(23,)), 23, 24, CONFIG["visibility_min"]) is None


def test_knee_difference_needs_both_knees() -> None:
    assert knee_difference(Features(0, {"knee_l": 90.0, "knee_r": 100.0}, {}, {})) == 10.0
    assert knee_difference(Features(0, {"knee_l": 90.0, "knee_r": None}, {}, {})) is None
