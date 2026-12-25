"""Tests for posecoach.ghost (V4): similarity normalization and phase matching."""

import pytest

from posecoach import core
from posecoach.ghost import GhostSample, normalize, pick, place
from posecoach.reps import RepState

W = H = 1000


def frame(hip=(500.0, 600.0), torso=200.0, knee=(540.0, 800.0), v=1.0):
    lm = [core.Landmark(0.0, 0.0, 0.0, 0.0) for _ in range(33)]

    def put(i, x, y, vis=v):
        lm[i] = core.Landmark(x / W, y / H, 0.0, vis)

    put(core.LEFT_HIP, hip[0] - 20, hip[1])
    put(core.RIGHT_HIP, hip[0] + 20, hip[1])
    put(core.LEFT_SHOULDER, hip[0] - 20, hip[1] - torso)
    put(core.RIGHT_SHOULDER, hip[0] + 20, hip[1] - torso)
    put(core.LEFT_KNEE, *knee)
    return core.PoseFrame(0, tuple(lm), W, H)


def test_worked_example_normalize_then_place_on_another_person():
    ref = normalize(frame(), 0.5)
    assert ref is not None and ref.scale == pytest.approx(200.0)
    assert ref.points[core.LEFT_KNEE] == pytest.approx((0.2, 1.0))
    # Current person: hips (300, 400), torso 100 px -> knee at (320, 500).
    placed = place(ref.points, (300.0, 400.0), 100.0)
    assert placed[core.LEFT_KNEE] == pytest.approx((320.0, 500.0))


def test_hidden_points_stay_none_and_no_torso_gives_none():
    ref = normalize(frame(v=1.0), 0.5)
    assert ref.points[0] is None  # never set: visibility 0
    assert normalize(frame(v=0.1), 0.5) is None


def samples():
    # Angles 170 -> 100 (down) -> 170 (up); one marker point per sample.
    angles = [170, 150, 120, 100, 120, 150, 170]
    return [GhostSample(a, [(float(i), 0.0)]) for i, a in enumerate(angles)]


def test_pick_uses_the_matching_half():
    s = samples()
    assert pick(s, 121, RepState.DESCENDING) == [(2.0, 0.0)]
    assert pick(s, 121, RepState.ASCENDING) == [(4.0, 0.0)]


def test_pick_at_the_bottom_and_standing():
    s = samples()
    assert pick(s, 95, RepState.BOTTOM) == [(3.0, 0.0)]
    assert pick(s, 168, RepState.UP) == [(0.0, 0.0)]


def test_pick_without_samples_gives_none():
    assert pick([], 120, RepState.DESCENDING) is None
