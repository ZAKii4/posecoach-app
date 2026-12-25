"""Tests for posecoach.fatigue (F10): ascent speed and velocity loss."""

import pytest

from posecoach.fatigue import FatigueMonitor, ascent_speed
from posecoach.features import Features
from posecoach.reps import RepEvent

CONFIG = {"fatigue": {"vl_alert_pct": 30}, "tempo": {"bottom_band_deg": 5}}
BAND = 5.0
S = 1_000_000  # microseconds per second


def event(rise_s: float, bottom=100.0, top=170.0, counted=True, joint="knee") -> RepEvent:
    """A rep: 1 s down to `bottom`, then `rise_s` s up to `top` (sample every 0.1 s)."""
    samples = []
    t = 0
    for k in range(10):  # descent from 170 to bottom
        samples.append((t, top - (top - bottom) * k / 9))
        t += S // 10
    n = round(rise_s * 10)
    for k in range(1, n + 1):  # ascent
        samples.append((t, bottom + (top - bottom) * k / n))
        t += S // 10
    feats = tuple(Features(ts, {f"{joint}_l": a, f"{joint}_r": a}, {}) for ts, a in samples)
    return RepEvent(1, 0, t, counted, (), feats)


def test_ascent_speed_worked_example():
    # 70 degrees in 0.7 s = 100 deg/s (see docs/concepts/09-fatigue.md).
    assert ascent_speed(event(0.7), "squat", BAND) == pytest.approx(100.0)


def test_slower_ascent_gives_a_smaller_speed():
    assert ascent_speed(event(1.0), "squat", BAND) == pytest.approx(70.0)


def test_velocity_loss_worked_example_triggers_the_alert():
    monitor = FatigueMonitor(CONFIG)
    first = monitor.update(event(0.7), "squat")
    assert first.loss_pct == pytest.approx(0.0) and not first.alert
    last = monitor.update(event(1.0), "squat")
    assert last.loss_pct == pytest.approx(30.0) and last.alert


def test_just_below_threshold_does_not_alert():
    monitor = FatigueMonitor(CONFIG)
    monitor.update(event(0.7), "squat")
    assert not monitor.update(event(0.9), "squat").alert  # 22.2 %


def test_best_speed_is_a_running_maximum():
    monitor = FatigueMonitor(CONFIG)
    monitor.update(event(1.0), "squat")
    faster = monitor.update(event(0.7), "squat")
    assert faster.loss_pct == pytest.approx(0.0)  # a faster rep becomes the new reference


def test_uncounted_attempt_is_ignored():
    monitor = FatigueMonitor(CONFIG)
    assert monitor.update(event(0.7, counted=False), "squat") is None


def test_no_usable_angle_gives_none():
    empty = RepEvent(1, 0, 10, True, (), (Features(0, {"knee_l": None, "knee_r": None}, {}),))
    assert ascent_speed(empty, "squat", BAND) is None
    assert FatigueMonitor(CONFIG).update(empty, "squat") is None


def test_dips_use_the_elbow():
    assert ascent_speed(event(0.7, joint="elbow"), "dips", BAND) == pytest.approx(100.0)
    assert ascent_speed(event(0.7, joint="elbow"), "squat", BAND) is None


def test_reset_forgets_the_reference():
    monitor = FatigueMonitor(CONFIG)
    monitor.update(event(0.7), "squat")
    monitor.reset()
    assert monitor.update(event(1.0), "squat").loss_pct == pytest.approx(0.0)


def pause_event(pause_s: float, wobble: float = 1.0) -> RepEvent:
    """1 s down to 100, a still pause at the bottom (+- wobble deg), 0.7 s up to 170."""
    samples, t = [], 0
    for k in range(10):
        samples.append((t, 170 - 70 * k / 9))
        t += S // 10
    for k in range(round(pause_s * 10)):
        samples.append((t, 100 + (wobble if k % 2 else -wobble * 0.5)))
        t += S // 10
    samples.append((t, 100.0))
    t += S // 10
    for k in range(1, 8):
        samples.append((t, 100 + 70 * k / 7))
        t += S // 10
    feats = tuple(Features(ts, {"knee_l": a, "knee_r": a}, {}) for ts, a in samples)
    return RepEvent(1, 0, t, True, (), feats)


def test_the_bottom_pause_does_not_change_the_ascent_speed():
    """D4: the lowest point may fall anywhere in the pause; the band cuts it out."""
    speeds = [ascent_speed(pause_event(p), "squat", BAND) for p in (0.0, 0.3, 0.6)]
    assert speeds[0] == pytest.approx(100.0)
    assert speeds[1] == pytest.approx(100.0) and speeds[2] == pytest.approx(100.0)
