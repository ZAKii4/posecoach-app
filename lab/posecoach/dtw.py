"""M7: Dynamic Time Warping with a Sakoe-Chiba band, and a score out of 100."""

import math
from collections.abc import Sequence
from dataclasses import dataclass

import numpy as np


@dataclass(frozen=True)
class DtwResult:
    distance: float  # total cost along the best path
    path: list[tuple[int, int]]
    cost: np.ndarray  # cumulative cost matrix, inf outside the band

    @property
    def normalized(self) -> float:
        """Mean cost per aligned pair."""
        return self.distance / len(self.path)


def dtw(a: Sequence, b: Sequence, band: int) -> DtwResult:
    """Align two sequences of values or vectors.

    D(i, j) = d(a_i, b_j) + min(D(i-1, j), D(i, j-1), D(i-1, j-1)), d being Euclidean.
    Only cells with |i - j| <= band are computed; the band is widened to the length
    difference so that a path always exists.
    """
    x, y = np.asarray(a, dtype=float), np.asarray(b, dtype=float)
    if len(x) == 0 or len(y) == 0:
        raise ValueError("empty sequence")
    # None becomes NaN in a float array: refuse it instead of returning a NaN distance.
    if not (np.isfinite(x).all() and np.isfinite(y).all()):
        raise ValueError("sequences must contain only finite values")
    x, y = x.reshape(len(x), -1), y.reshape(len(y), -1)
    n, m = len(x), len(y)
    band = max(band, abs(n - m))

    cost = np.full((n + 1, m + 1), np.inf)
    cost[0, 0] = 0.0
    for i in range(1, n + 1):
        for j in range(max(1, i - band), min(m, i + band) + 1):
            local = np.linalg.norm(x[i - 1] - y[j - 1])
            cost[i, j] = local + min(cost[i - 1, j - 1], cost[i - 1, j], cost[i, j - 1])

    i, j = n, m
    path = [(n - 1, m - 1)]
    while (i, j) != (1, 1):
        # On ties the diagonal comes first.
        i, j = min(((i - 1, j - 1), (i - 1, j), (i, j - 1)), key=lambda cell: cost[cell])
        path.append((i - 1, j - 1))
    return DtwResult(float(cost[n, m]), path[::-1], cost[1:, 1:])


def score(distance: float, scale: float) -> float:
    """Map a normalized DTW distance to (0, 100]: 100 * exp(-distance / scale)."""
    return 100 * math.exp(-distance / scale)
