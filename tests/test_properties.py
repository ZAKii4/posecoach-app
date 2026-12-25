"""Property tests: invariants that must hold for any input, not just the cases we thought of."""

import math
from pathlib import Path

import pytest
from hypothesis import given, settings
from hypothesis import strategies as st

from eval.agreement import cohen_kappa
from eval.eval_fall import wilson
from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.features import Features, joint_angle
from posecoach.reps import RepCounter
from posecoach.stabilizer import Stabilizer

CONFIG = load_thresholds(Path(__file__).resolve().parents[1] / "config" / "thresholds.json")
coordinate = st.floats(-1000, 1000, allow_nan=False, allow_infinity=False)
point = st.tuples(coordinate, coordinate)


@given(point, point, point)
def test_a_joint_angle_is_between_0_and_180_or_none(a, b, c) -> None:
    angle = joint_angle(a, b, c)
    assert angle is None or 0 <= angle <= 180


@given(point, point, point, point, st.floats(0.1, 10))
def test_a_joint_angle_ignores_position_and_scale(a, b, c, shift, scale) -> None:
    def moved(p):
        return (p[0] * scale + shift[0], p[1] * scale + shift[1])

    # Pixel coordinates are never this close: below 1e-6 a shift of 1.0 rounds the segment to 0.
    if min(math.dist(a, b), math.dist(c, b)) < 1e-6:
        return
    before, after = joint_angle(a, b, c), joint_angle(moved(a), moved(b), moved(c))
    if before is None or after is None:
        return  # a segment too short to have a direction: both may refuse, or only one
    assert after == pytest.approx(before, abs=0.5)


@settings(max_examples=60)
@given(st.lists(st.one_of(st.none(), st.floats(0, 180)), min_size=1, max_size=300))
def test_the_rep_count_never_decreases_and_grows_by_at_most_one(angles) -> None:
    counter = RepCounter(CONFIG)
    previous = 0
    for i, angle in enumerate(angles):
        counter.update(Features(i * 40_000, {"knee_l": angle, "knee_r": angle}, {}), "squat")
        assert previous <= counter.count <= previous + 1
        previous = counter.count


@given(st.integers(1, 500).flatmap(lambda n: st.tuples(st.integers(0, n), st.just(n))))
def test_the_wilson_interval_contains_the_rate_and_stays_in_0_1(pair) -> None:
    k, n = pair
    low, high = wilson(k, n)
    assert 0 <= low <= k / n <= high <= 1


@given(st.lists(st.tuples(st.integers(0, 1), st.integers(0, 1)), min_size=1, max_size=60))
def test_kappa_is_between_minus_one_and_one_or_undefined(pairs) -> None:
    kappa = cohen_kappa([a for a, _ in pairs], [b for _, b in pairs])
    assert kappa is None or -1 - 1e-9 <= kappa <= 1 + 1e-9


frames = st.lists(
    st.tuples(
        st.integers(1_000, 3_000_000),  # microseconds since the previous image
        st.lists(
            st.tuples(
                st.floats(-2, 3, allow_nan=False),
                st.floats(-2, 3, allow_nan=False),
                st.floats(0, 1),
            ),
            min_size=33,
            max_size=33,
        ),
    ),
    min_size=1,
    max_size=25,
)


@settings(max_examples=40)
@given(frames)
def test_the_stabilizer_never_outputs_a_non_finite_value(steps) -> None:
    stabilizer, t = Stabilizer(CONFIG), 0
    for dt, points in steps:
        t += dt
        landmarks = tuple(Landmark(x, y, 0.0, v) for x, y, v in points)
        out = stabilizer.update(PoseFrame(t, landmarks, 480, 640))
        assert len(out.landmarks) == 33
        assert all(math.isfinite(p.x) and math.isfinite(p.y) for p in out.landmarks)
        assert [p.v for p in out.landmarks] == [v for _, _, v in points]
