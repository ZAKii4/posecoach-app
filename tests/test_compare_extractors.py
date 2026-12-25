"""A3: synchronization and agreement on synthetic series with a known shift and noise."""

import math

import numpy as np

from eval.compare_extractors import agreement, best_lag, resample, shift

STEP = 1 / 30


def knee(t: float) -> float:
    """Irregular squats (varying period), so that the correlation has one clear peak."""
    return 120 + 50 * math.cos(2 * math.pi * (t / 2.0 + 0.05 * t * t / 10))


def test_resample_interpolates_and_keeps_long_gaps_empty():
    samples = [(0.0, 0.0), (0.1, 10.0), (0.2, None), (0.5, 50.0)]
    out = resample(samples, 0.05)
    assert out[1] == 5.0
    assert np.isnan(out[4])  # 0.1 -> 0.5 is a gap of 0.4 s > 2 steps


def test_known_shift_and_noise_are_recovered():
    rng = np.random.default_rng(0)
    true_shift, sigma, bias = 1.37, 2.0, 3.0
    a = np.array([knee(k * STEP) for k in range(600)]) + rng.normal(0, sigma, 600)
    # b sees the same movement `true_shift` s earlier in its own clock, with a bias and noise.
    b = np.array([knee(k * STEP + true_shift) for k in range(600)]) + bias
    b += rng.normal(0, sigma, 600)
    lag = best_lag(a, b, STEP, max_lag_s=3.0, min_overlap=60)
    assert abs(lag - true_shift) < STEP / 2
    ag = agreement(a, shift(b, lag, STEP, len(a)))
    assert abs(ag["bias"] - bias) < 0.5
    # difference of two independent noises: SD = sigma * sqrt(2)
    half_width = (ag["loa"][1] - ag["loa"][0]) / 2
    assert abs(half_width - 1.96 * sigma * math.sqrt(2)) < 1.0
    assert ag["rmse"] >= ag["mae"] > 0


def test_agreement_needs_three_pairs():
    assert agreement(np.array([1.0, np.nan]), np.array([1.0, 2.0])) is None
