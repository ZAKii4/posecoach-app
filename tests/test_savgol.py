"""D4: Savitzky-Golay (local quadratic least squares on the real timestamps)."""

import math
import random
from pathlib import Path

import pytest

from posecoach.core import load_thresholds
from posecoach.savgol import savgol

CONFIG = load_thresholds(Path(__file__).parents[1] / "config/thresholds.json")


def test_a_parabola_is_reproduced_exactly_with_its_derivative() -> None:
    times = [k / 25 for k in range(40)]
    values = [3 + 2 * t - 5 * t * t for t in times]
    smooth, slope = savgol(times, values, window=7)
    for t, v, s, d in zip(times, values, smooth, slope, strict=True):
        assert s == pytest.approx(v, abs=1e-9)
        assert d == pytest.approx(2 - 10 * t, abs=1e-9)


def test_irregular_times_and_missing_values() -> None:
    rng = random.Random(1)
    times, t = [], 0.0
    for _ in range(50):
        t += rng.uniform(0.03, 0.05)
        times.append(t)
    values: list[float | None] = [1 + 4 * x for x in times]
    values[10] = values[11] = None
    smooth, slope = savgol(times, values, window=9)
    assert smooth[10] is None and slope[11] is None  # never invented
    for i, x in enumerate(times):
        if values[i] is not None:
            assert smooth[i] == pytest.approx(1 + 4 * x, abs=1e-9)
            assert slope[i] == pytest.approx(4, abs=1e-9)


def test_noise_is_reduced_on_a_flat_signal() -> None:
    rng = random.Random(2)
    times = [k / 25 for k in range(400)]
    values = [rng.gauss(0, 1) for _ in times]
    smooth, _ = savgol(times, values, window=11)
    inner = smooth[20:-20]
    sd = math.sqrt(sum(v * v for v in inner) / len(inner))
    # Theory for a centred quadratic fit over 11 points: variance ratio 0.207 (sd 0.455).
    assert 0.35 < sd < 0.55


def test_too_few_points_gives_none() -> None:
    smooth, slope = savgol([0.0, 0.04], [1.0, 2.0], window=5)
    assert smooth == [None, None] and slope == [None, None]
