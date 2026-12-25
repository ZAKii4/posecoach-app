"""A1: the Stabilizer runs the filter named in the config, with the same rules for every filter."""

import json
import random
from pathlib import Path

import numpy as np
import pytest

from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.stabilizer import METHODS, OneEuroFilter, Stabilizer

CONFIG = load_thresholds(Path(__file__).parents[1] / "config/thresholds.json")
SMOOTHING = ("moving_average", "kalman", "one_euro")


def with_method(method: str, **one_euro: float) -> dict:
    config = json.loads(json.dumps(CONFIG))
    config["stabilizer"]["method"] = method
    config["one_euro"].update(one_euro)
    return config


def frame(t_us: int, x: float, visibility: float = 1.0) -> PoseFrame:
    return PoseFrame(t_us, tuple(Landmark(x, 0.5, 0.0, visibility) for _ in range(33)), 480, 640)


def run(stabilizer: Stabilizer, xs: list[float], fps: int = 25) -> list[float]:
    return [
        stabilizer.update(frame(i * 1_000_000 // fps, x)).landmarks[0].x for i, x in enumerate(xs)
    ]


def test_the_methods_are_listed_and_an_unknown_one_is_refused() -> None:
    assert METHODS == ("none", "moving_average", "kalman", "one_euro")
    with pytest.raises(ValueError, match="stabilizer.method"):
        Stabilizer(with_method("median"))


def test_none_returns_the_measurements() -> None:
    xs = [0.5 + 0.01 * k for k in range(10)]
    assert run(Stabilizer(with_method("none")), xs) == pytest.approx(xs)


@pytest.mark.parametrize("method", SMOOTHING)
def test_noise_at_rest_is_reduced(method: str) -> None:
    rng = random.Random(0)
    xs = [0.5 + rng.gauss(0, 0.01) for _ in range(200)]
    out = run(Stabilizer(with_method(method)), xs)
    assert np.std(out[50:]) < 0.7 * np.std(xs[50:])


@pytest.mark.parametrize("method", SMOOTHING)
def test_invisible_points_pass_unchanged_and_gaps_restart(method: str) -> None:
    stabilizer = Stabilizer(with_method(method))
    run(stabilizer, [0.2] * 20)
    hidden = frame(20 * 40_000, 0.9, visibility=0.1)
    assert stabilizer.update(hidden).landmarks[0] == hidden.landmarks[0]
    late = stabilizer.update(frame(21 * 40_000 + 10_000_000, 0.8))
    assert late.landmarks[0].x == pytest.approx(0.8)


@pytest.mark.parametrize("method", SMOOTHING)
def test_a_non_finite_point_leaves_as_invisible(method: str) -> None:
    stabilizer = Stabilizer(with_method(method))
    run(stabilizer, [0.5] * 5)
    bad = PoseFrame(
        5 * 40_000, tuple(Landmark(float("nan"), 0.5, 0.0, 1.0) for _ in range(33)), 480, 640
    )
    assert stabilizer.update(bad).landmarks[0] == Landmark(0.0, 0.0, 0.0, 0.0)


@pytest.mark.parametrize("method", ("kalman", "one_euro"))
def test_a_jump_is_trusted_less_when_visibility_is_low(method: str) -> None:
    def after_jump(visibility: float) -> float:
        stabilizer = Stabilizer(with_method(method))
        run(stabilizer, [0.5] * 50)
        return stabilizer.update(frame(50 * 40_000, 0.6, visibility)).landmarks[0].x

    sure, doubtful = after_jump(1.0), after_jump(0.55)
    assert 0.5 < doubtful < sure < 0.6


def test_one_euro_follows_fast_moves_better_when_beta_grows() -> None:
    # A ramp at 2 units/s: the speed term raises the cutoff, so the lag shrinks.
    xs = [0.0] * 10 + [0.08 * k for k in range(1, 15)]
    slow = run(Stabilizer(with_method("one_euro", beta=0.0)), xs)
    fast = run(Stabilizer(with_method("one_euro", beta=20.0)), xs)
    assert abs(fast[-1] - xs[-1]) < 0.5 * abs(slow[-1] - xs[-1])


def test_the_one_euro_weight_scales_the_cutoff() -> None:
    # Weight 1 is the plain low-pass step alpha = 1 / (1 + 1 / (2 pi fc dt)); a smaller weight
    # lowers the cutoff, so the output moves less towards a doubtful measurement.
    plain, weighted = OneEuroFilter(1.0, 0.0, 1.0), OneEuroFilter(1.0, 0.0, 1.0)
    for f in (plain, weighted):
        f.update(0.0, 0.0)
    alpha = 1 / (1 + 1 / (2 * np.pi * 1.0 * 0.04))
    assert plain.update(1.0, 0.04) == pytest.approx(alpha)
    assert weighted.update(1.0, 0.04, weight=0.25) == pytest.approx(
        1 / (1 + 1 / (2 * np.pi * 0.25 * 0.04))
    )


def test_jump_squats_are_not_smoothed() -> None:
    # A jump height is a flight time; a causal filter moves take-off and landing (A1).
    stabilizer = Stabilizer(CONFIG)
    assert stabilizer.applies_to("squat") and stabilizer.applies_to("dips")
    assert not stabilizer.applies_to("jump_squat")
