"""M3: the Stabilizer smooths a whole PoseFrame; measurement noise grows as visibility falls."""

import pytest

from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.stabilizer import Stabilizer

CONFIG = load_thresholds(__import__("pathlib").Path(__file__).parents[1] / "config/thresholds.json")


def frame(t_us: int, x: float, visibility: float = 1.0, y: float = 0.5) -> PoseFrame:
    """33 identical points at (x, y) with the given visibility."""
    return PoseFrame(t_us, tuple(Landmark(x, y, 0.0, visibility) for _ in range(33)), 480, 640)


def run(stabilizer: Stabilizer, xs: list[float], visibility: float = 1.0, fps: int = 25):
    return [stabilizer.update(frame(i * 1_000_000 // fps, x, visibility)) for i, x in enumerate(xs)]


# Noise reduction is tested for every method in test_stabilizer_methods.py (A1).


def test_a_jump_is_trusted_less_when_visibility_is_low() -> None:
    def after_jump(visibility: float) -> float:
        stabilizer = Stabilizer(CONFIG)
        run(stabilizer, [0.5] * 50)
        return stabilizer.update(frame(50 * 40_000, 0.6, visibility)).landmarks[0].x

    sure, doubtful = after_jump(1.0), after_jump(0.55)
    assert 0.5 < doubtful < sure < 0.6


def test_an_invisible_point_is_passed_through_unchanged() -> None:
    stabilizer = Stabilizer(CONFIG)
    run(stabilizer, [0.5] * 20)
    raw = frame(20 * 40_000, 0.9, visibility=0.1)
    out = stabilizer.update(raw)
    assert out.landmarks[0] == raw.landmarks[0]  # same coordinates and visibility: no invention


def test_visibility_and_time_are_copied_and_the_input_is_not_modified() -> None:
    stabilizer = Stabilizer(CONFIG)
    raw = frame(1234, 0.5, visibility=0.8)
    before = raw.landmarks
    out = stabilizer.update(raw)
    assert out.t == 1234 and (out.width, out.height) == (480, 640)
    assert all(p.v == 0.8 for p in out.landmarks)
    assert raw.landmarks is before


def test_a_long_gap_restarts_the_filter() -> None:
    stabilizer = Stabilizer(CONFIG)
    run(stabilizer, [0.2] * 30)
    late = stabilizer.update(frame(30 * 40_000 + 10_000_000, 0.8))
    assert late.landmarks[0].x == pytest.approx(0.8)  # no memory of the old position


def test_a_non_finite_coordinate_is_not_propagated() -> None:
    stabilizer = Stabilizer(CONFIG)
    run(stabilizer, [0.5] * 10)
    bad = PoseFrame(
        10 * 40_000,
        tuple(Landmark(float("nan"), 0.5, 0.0, 1.0) for _ in range(33)),
        480,
        640,
    )
    out = stabilizer.update(bad)
    assert out.landmarks[0] == Landmark(0.0, 0.0, 0.0, 0.0)  # finite and invisible
