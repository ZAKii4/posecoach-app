"""Tests for posecoach.jump_height (V2): ballistic height from the flight time."""

import pytest

from posecoach.features import Features
from posecoach.jump_height import GRAVITY, jump_height
from posecoach.reps import RepEvent

CONFIG = {
    "jump_squat": {"flight_rise": 0.15, "ground_ratio": 0.5},
    "jump_height": {"torso_m": 0.5, "ground_percentile": 0.75},
}


def jump_event(flight_s: float, step_us: int, visible=True):
    """Ankle height in torso lengths (y down): on the ground, one parabolic flight, ground."""
    lead = tail = int(0.8e6 / step_us)  # 0.8 s on the ground before and after, as in a real set
    v0 = GRAVITY * flight_s / 2
    takeoff = lead * step_us
    landing = takeoff + flight_s * 1e6
    t, samples = 0, []
    while t <= landing + tail * step_us:
        if takeoff <= t <= landing:
            s = (t - takeoff) / 1e6
            rise_m = v0 * s - GRAVITY * s * s / 2
        else:
            rise_m = 0.0
        ankle = 2.0 - rise_m / CONFIG["jump_height"]["torso_m"] if visible else None
        samples.append(Features(int(t), {}, {}, {"ankle_y": ankle}))
        t += step_us
    return RepEvent(1, 0, int(t), True, (), tuple(samples))


def test_worked_example_half_a_second_is_30_cm():
    assert GRAVITY * 0.5**2 / 8 == pytest.approx(0.306, abs=1e-3)


def test_fine_sampling_recovers_the_height_to_2_mm():
    result = jump_height(jump_event(0.5, 1000), CONFIG)
    assert result is not None
    assert result.height_m == pytest.approx(GRAVITY * 0.5**2 / 8, abs=0.002)
    assert result.flight_s == pytest.approx(0.5, abs=0.005)


def test_25_fps_recovers_the_height_to_2_cm():
    for flight in (0.4, 0.5, 0.6):
        result = jump_height(jump_event(flight, 40_000), CONFIG)
        assert result is not None
        assert result.height_m == pytest.approx(GRAVITY * flight**2 / 8, abs=0.02)


def test_a_longer_flight_is_higher():
    low = jump_height(jump_event(0.4, 40_000), CONFIG)
    high = jump_height(jump_event(0.6, 40_000), CONFIG)
    assert low and high and high.height_m > low.height_m


def test_no_flight_gives_none():
    flat = RepEvent(
        1, 0, 10, True, (), tuple(Features(i, {}, {}, {"ankle_y": 2.0}) for i in range(30))
    )
    assert jump_height(flat, CONFIG) is None


def test_invisible_ankle_gives_none():
    assert jump_height(jump_event(0.5, 40_000, visible=False), CONFIG) is None
