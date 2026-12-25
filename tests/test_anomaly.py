"""R1 (D6): tests for Mahalanobis atypical repetition detection."""

from pathlib import Path

import pytest

from posecoach.anomaly import AnomalyDetector
from posecoach.core import load_thresholds

CONFIG = load_thresholds(Path(__file__).parents[1] / "config/thresholds.json")


def test_needs_minimum_reference_then_flags_atypical_rep() -> None:
    d = AnomalyDetector(CONFIG)
    # 3 consistent squats: range ~115 deg, descent ~1.0 s, ascent ~0.8 s
    assert d.update(114.0, 1.00, 0.80) is None
    assert d.update(116.0, 1.05, 0.82) is None
    assert d.update(115.0, 0.98, 0.78) is None

    normal = d.update(115.5, 1.02, 0.81)
    assert normal is not None
    assert not normal.atypical
    assert normal.distance < 1.0

    # Sudden shallow rep (amplitude anomaly)
    shallow = d.update(75.0, 1.00, 0.80)
    assert shallow is not None
    assert shallow.atypical
    assert shallow.driver == "amplitude"

    # Sudden very slow descent (descent anomaly)
    slow = d.update(115.0, 2.20, 0.80)
    assert slow is not None
    assert slow.atypical
    assert slow.driver == "descent"


def test_non_finite_input_returns_none() -> None:
    d = AnomalyDetector(CONFIG)
    assert d.update(float("nan"), 1.0, 0.8) is None
    assert d.update(110.0, 1.0, float("inf")) is None
    assert pytest.approx(0.0) == 0.0
