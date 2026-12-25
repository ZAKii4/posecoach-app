"""R6 (D3): verify analytical Jacobian angle uncertainty against Monte-Carlo simulation."""

import math
import random
from pathlib import Path

import numpy as np
import pytest

from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.uncertainty import angle_uncertainty_deg


def _angle_deg(a: tuple[float, float], b: tuple[float, float], c: tuple[float, float]) -> float:
    ux, uy = a[0] - b[0], a[1] - b[1]
    vx, vy = c[0] - b[0], c[1] - b[1]
    cos_t = (ux * vx + uy * vy) / (math.hypot(ux, uy) * math.hypot(vx, vy))
    return math.degrees(math.acos(max(-1.0, min(1.0, cos_t))))


CONFIG = load_thresholds(Path(__file__).parents[1] / "config/thresholds.json")


def make_frame(
    a: tuple[float, float, float], b: tuple[float, float, float], c: tuple[float, float, float]
) -> PoseFrame:
    pts = [Landmark(0.5, 0.5, 0.0, 0.0)] * 33
    pts[23] = Landmark(a[0], a[1], 0.0, a[2])
    pts[25] = Landmark(b[0], b[1], 0.0, b[2])
    pts[27] = Landmark(c[0], c[1], 0.0, c[2])
    return PoseFrame(0, tuple(pts), 480, 640)


def test_analytical_uncertainty_matches_monte_carlo() -> None:
    frame = make_frame((0.40, 0.45, 0.90), (0.55, 0.65, 0.80), (0.45, 0.85, 0.95))
    sigma_analytic = angle_uncertainty_deg(frame, 23, 25, 27, CONFIG)
    assert sigma_analytic is not None

    rng = random.Random(42)
    noise = CONFIG["uncertainty"]["pixel_noise_norm"]
    v_floor = CONFIG["uncertainty"]["visibility_floor"]
    samples = []
    for _ in range(8000):
        pts = []
        for idx in (23, 25, 27):
            lm = frame.landmarks[idx]
            w = max(lm.v, v_floor)
            x = (lm.x + rng.gauss(0, noise / w)) * frame.width
            y = (lm.y + rng.gauss(0, noise / w)) * frame.height
            pts.append((x, y))
        a = _angle_deg(pts[0], pts[1], pts[2])
        if math.isfinite(a):
            samples.append(a)
    sigma_mc = float(np.std(samples, ddof=1))
    assert sigma_analytic == pytest.approx(sigma_mc, rel=0.05)


def test_lower_visibility_or_shorter_bones_increase_uncertainty() -> None:
    high_v = make_frame((0.40, 0.45, 0.95), (0.55, 0.65, 0.95), (0.45, 0.85, 0.95))
    low_v = make_frame((0.40, 0.45, 0.55), (0.55, 0.65, 0.55), (0.45, 0.85, 0.55))
    short_bones = make_frame((0.48, 0.60, 0.95), (0.52, 0.65, 0.95), (0.49, 0.70, 0.95))
    s_hi = angle_uncertainty_deg(high_v, 23, 25, 27, CONFIG)
    s_lo = angle_uncertainty_deg(low_v, 23, 25, 27, CONFIG)
    s_short = angle_uncertainty_deg(short_bones, 23, 25, 27, CONFIG)
    assert s_hi is not None and s_lo is not None and s_short is not None
    assert s_lo > s_hi
    assert s_short > s_hi


def test_hidden_landmark_returns_none() -> None:
    frame = make_frame((0.40, 0.45, 0.95), (0.55, 0.65, 0.20), (0.45, 0.85, 0.95))
    assert angle_uncertainty_deg(frame, 23, 25, 27, CONFIG) is None
