"""A4: classical counting baselines, to compare with the hysteresis automaton (`posecoach.reps`).

Both work OFFLINE on the whole knee-angle series (the automaton counts live, image by image):
- valleys: local minima whose prominence (depth below the lower of the two surrounding maxima,
  as in topography) is at least `prominence_deg`, kept from the most prominent, at least
  `min_distance_s` apart;
- autocorrelation: the dominant period T (highest autocorrelation peak between `min_period_s`
  and `max_period_s`), then the number of periods in the moving part (below mid-range).
Missing values (invisible joint) are interpolated between their neighbours for these baselines
only: an invisible image never creates a valley by itself.
Concept: docs/concepts/11-comptage-comparaison.md.
"""

import math
from collections.abc import Sequence

import numpy as np


def interpolate(values: Sequence[float | None], times: Sequence[float]) -> np.ndarray | None:
    """Linear interpolation over missing values; None with fewer than two known values."""
    t = np.asarray(times, dtype=float)
    known = np.array([v is not None and math.isfinite(v) for v in values])
    if known.sum() < 2:
        return None
    v = np.array([np.nan if not k else float(x) for x, k in zip(values, known, strict=True)])
    return np.interp(t, t[known], v[known])


def prominences(values: Sequence[float]) -> dict[int, float]:
    """Prominence of every interior local minimum (plateaus count once, at their first image)."""
    v = list(values)
    out: dict[int, float] = {}
    for i in range(1, len(v) - 1):
        if not (v[i] < v[i - 1] and v[i] <= v[i + 1]):
            continue
        left, j = v[i], i - 1
        while j >= 0 and v[j] >= v[i]:
            left = max(left, v[j])
            j -= 1
        right, j = v[i], i + 1
        while j < len(v) and v[j] >= v[i]:
            right = max(right, v[j])
            j += 1
        out[i] = min(left, right) - v[i]
    return out


def count_peaks(
    values: Sequence[float | None],
    times: Sequence[float],
    prominence_deg: float,
    min_distance_s: float,
) -> int:
    """Number of valleys at least `prominence_deg` deep and `min_distance_s` apart."""
    v = interpolate(values, times)
    if v is None:
        return 0
    candidates = [(p, i) for i, p in prominences(v).items() if p >= prominence_deg]
    kept: list[int] = []
    for _, i in sorted(candidates, reverse=True):
        if all(abs(times[i] - times[k]) >= min_distance_s for k in kept):
            kept.append(i)
    return len(kept)


def period_autocorr(
    values: Sequence[float | None],
    times: Sequence[float],
    min_period_s: float,
    max_period_s: float,
) -> float | None:
    """Dominant period (s): highest normalized autocorrelation peak in the allowed range."""
    v = interpolate(values, times)
    if v is None:
        return None
    dt = float(np.median(np.diff(np.asarray(times, dtype=float))))
    x = v - v.mean()
    energy = float(x @ x)
    if energy == 0:
        return None
    lo, hi = max(1, int(min_period_s / dt)), min(len(x) - 2, int(max_period_s / dt) + 1)
    if hi <= lo:
        return None
    ac = np.array([float(x[: len(x) - k] @ x[k:]) / energy for k in range(lo - 1, hi + 2)])
    lags = range(lo, hi + 1)
    peaks = [k for k in lags if ac[k - lo + 1] >= ac[k - lo] and ac[k - lo + 1] >= ac[k - lo + 2]]
    if not peaks:
        return None
    k = max(peaks, key=lambda lag: ac[lag - lo + 1])
    a, b, c = ac[k - lo], ac[k - lo + 1], ac[k - lo + 2]
    offset = 0.5 * (a - c) / (a - 2 * b + c) if a - 2 * b + c < 0 else 0.0
    return (k + offset) * dt


def count_autocorr(
    values: Sequence[float | None],
    times: Sequence[float],
    min_period_s: float,
    max_period_s: float,
    min_amplitude_deg: float,
) -> int:
    """Periods in the moving part. Each repetition spends half a period below mid-range, so
    from the first to the last image below it there are (n - 1) periods and a half."""
    v = interpolate(values, times)
    if v is None or float(v.max() - v.min()) < min_amplitude_deg:
        return 0
    period = period_autocorr(values, times, min_period_s, max_period_s)
    if period is None:
        return 0
    below = np.nonzero(v < (v.max() + v.min()) / 2)[0]
    span = times[below[-1]] - times[below[0]]
    return max(0, round(span / period - 0.5) + 1)
