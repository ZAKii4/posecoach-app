"""Tests for posecoach.stabilizer (M2 normalization, M3 filters)."""

import numpy as np
import pytest

from posecoach.core import Landmark, PoseFrame
from posecoach.stabilizer import Kalman1D, MovingAverage, OneEuroFilter, normalize


def pose(scale: float, dx: float, dy: float, hip_v: float = 1.0) -> PoseFrame:
    """Same body seen at a given scale and offset, in a 1000 x 2000 image (pixels)."""
    pixels = [(0.0, 0.0)] * 33
    pixels[11], pixels[12] = (-50, -200), (50, -200)
    pixels[23], pixels[24] = (-40, 0), (40, 0)
    pixels[25] = (-40, 150)
    landmarks = [
        Landmark((x * scale + dx) / 1000, (y * scale + dy) / 2000, 0.0, 1.0) for x, y in pixels
    ]
    landmarks[23] = Landmark(landmarks[23].x, landmarks[23].y, 0.0, hip_v)
    return PoseFrame(0, tuple(landmarks), 1000, 2000)


def test_normalize_is_invariant_to_distance_and_position() -> None:
    near = normalize(pose(2.0, 500, 1000), visibility_min=0.5)
    far = normalize(pose(0.5, 300, 700), visibility_min=0.5)
    for a, b in zip(near, far, strict=True):
        assert (a.x, a.y) == pytest.approx((b.x, b.y))


def test_normalize_uses_torso_units_in_pixel_space() -> None:
    knee = normalize(pose(1.0, 500, 1000), visibility_min=0.5)[25]
    assert (knee.x, knee.y) == pytest.approx((-0.2, 0.75))


def test_normalize_uses_the_visible_side_in_side_view() -> None:
    # Left hip hidden: hip (40, 0) and shoulder (50, -200) of the right side are used.
    hip = normalize(pose(1.0, 500, 1000, hip_v=0.2), visibility_min=0.5)[24]
    assert (hip.x, hip.y) == pytest.approx((0.0, 0.0))


def test_normalize_returns_none_when_both_hips_are_invisible() -> None:
    assert normalize(pose(1.0, 500, 1000), visibility_min=1.1) is None


def test_moving_average_over_last_samples() -> None:
    average = MovingAverage(window=3)
    assert [average.update(v) for v in (3.0, 6.0, 9.0, 12.0)] == [3.0, 4.5, 6.0, 9.0]


def test_kalman_first_step_matches_hand_computation() -> None:
    kalman = Kalman1D(process_noise=0.0, measurement_noise=1.0)
    assert kalman.update(10.0, 0.0) == 10.0
    # P = I. Predict with dt = 1: P00 = 2. Gain = 2 / (2 + 1). Estimate = 10 + 2/3 * 3.
    assert kalman.update(13.0, 1.0) == pytest.approx(12.0)


@pytest.mark.parametrize(
    "make",
    [lambda: Kalman1D(0.01, 0.005), lambda: OneEuroFilter(1.0, 0.0, 1.0)],
    ids=["kalman", "one_euro"],
)
def test_filter_reduces_noise_on_a_still_signal(make) -> None:
    noisy = 1.0 + np.random.default_rng(0).normal(0, 0.05, 300)
    smoother = make()
    output = [smoother.update(value, i / 30) for i, value in enumerate(noisy)]
    assert np.std(output[100:]) < np.std(noisy[100:])


def test_kalman_without_measurement_keeps_predicting() -> None:
    kalman = Kalman1D(0.01, 0.005)
    kalman.update(1.0, 0.0)
    assert kalman.update(None, 1 / 30) is None
    assert kalman.update(1.0, 2 / 30) == pytest.approx(1.0)
