"""Tests for lab/posecoach/mobility.py: knee, shin and trunk at the deepest image."""

import pytest

from posecoach.features import Features
from posecoach.mobility import MobilityMonitor, deepest


def feature(t: int, knee: float | None, shin: float | None = 20.0, trunk: float = 30.0):
    angles: dict[str, float | None] = {"trunk": trunk}
    if knee is not None:
        angles |= {"knee_l": knee, "knee_r": knee}
    if shin is not None:
        angles |= {"shin_l": shin, "shin_r": shin + 2}
    return Features(t, angles, {}, {})


def test_values_are_read_at_the_lowest_knee_angle() -> None:
    rep = [feature(0, 170, 5, 5), feature(1, 100, 25, 30), feature(2, 70, 35, 40), feature(3, 120)]
    m = deepest(rep)
    assert m.knee == 70 and m.shin == pytest.approx(36) and m.trunk == 40


def test_no_visible_knee_gives_none_and_a_hidden_shin_stays_none() -> None:
    assert deepest([feature(0, None), feature(1, None)]) is None
    assert deepest([feature(0, 90, shin=None)]).shin is None


def test_the_monitor_keeps_the_deepest_repetition() -> None:
    monitor = MobilityMonitor()
    monitor.update([feature(0, 170), feature(1, 95, 25), feature(2, 170)])
    monitor.update([feature(3, 170), feature(4, 72, 38), feature(5, 170)])
    monitor.update([feature(6, 170), feature(7, 88, 30), feature(8, 170)])
    best = monitor.best
    assert best.knee == 72 and best.shin == pytest.approx(39)
    assert monitor.count == 3
