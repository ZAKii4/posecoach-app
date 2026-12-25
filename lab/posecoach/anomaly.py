"""R1 (D6): atypical repetition detection via regularized Mahalanobis distance.

Each repetition is summarized by 3 kinematic descriptors: [range_deg, descent_s, ascent_s].
Once at least `anomaly.min_reference` clean repetitions have been seen in the session, the
detector estimates the user's own mean mu and 3x3 covariance Sigma, regularized by physical
variance floors (floor_range_deg^2, floor_time_s^2, floor_time_s^2) so a very consistent
user never produces a singular covariance or false alarms from tiny variations.

Mahalanobis distance: d_M = sqrt((x - mu)^T Sigma_reg^{-1} (x - mu)).
A repetition is flagged atypical when d_M >= `anomaly.threshold`, together with its main
driver ('amplitude', 'descent', or 'ascent').
Mirror: app/lib/coaching/anomaly.dart.
"""

from dataclasses import dataclass
from math import isfinite, sqrt
from typing import Any

NAMES = ("amplitude", "descent", "ascent")


@dataclass(frozen=True)
class AnomalyResult:
    distance: float
    atypical: bool
    driver: str


def _invert_3x3(m: list[list[float]]) -> list[list[float]] | None:
    a, b, c = m[0]
    d, e, f = m[1]
    g, h, i = m[2]
    c00 = e * i - f * h
    c01 = -(d * i - f * g)
    c02 = d * h - e * g
    det = a * c00 + b * c01 + c * c02
    if not isfinite(det) or abs(det) <= 1e-12:
        return None
    c10 = -(b * i - c * h)
    c11 = a * i - c * g
    c12 = -(a * h - b * g)
    c20 = b * f - c * e
    c21 = -(a * f - c * d)
    c22 = a * e - b * d
    inv = 1.0 / det
    return [
        [c00 * inv, c10 * inv, c20 * inv],
        [c01 * inv, c11 * inv, c21 * inv],
        [c02 * inv, c12 * inv, c22 * inv],
    ]


class AnomalyDetector:
    """Personalized multivariate outlier detector for repetitions in a session."""

    def __init__(self, config: dict[str, Any]) -> None:
        cfg = config["anomaly"]
        self.min_reference = int(cfg["min_reference"])
        self.threshold = float(cfg["threshold"])
        fr = float(cfg["floor_range_deg"])
        ft = float(cfg["floor_time_s"])
        self._floors = (fr * fr, ft * ft, ft * ft)
        self._history: list[tuple[float, float, float]] = []

    def update(
        self,
        range_deg: float,
        descent_s: float,
        ascent_s: float,
        *,
        learn: bool = True,
    ) -> AnomalyResult | None:
        """Score a repetition against earlier clean repetitions; None before `min_reference`."""
        x = (float(range_deg), float(descent_s), float(ascent_s))
        if not all(isfinite(v) for v in x):
            return None
        result: AnomalyResult | None = None
        if len(self._history) >= self.min_reference:
            n = len(self._history)
            mu = [sum(row[j] for row in self._history) / n for j in range(3)]
            diff = [x[j] - mu[j] for j in range(3)]
            cov = [[0.0] * 3 for _ in range(3)]
            for row in self._history:
                d = [row[j] - mu[j] for j in range(3)]
                for r in range(3):
                    for c in range(3):
                        cov[r][c] += d[r] * d[c]
            denom = max(1, n - 1)
            for r in range(3):
                for c in range(3):
                    cov[r][c] /= denom
                cov[r][r] += self._floors[r]
            inv = _invert_3x3(cov)
            if inv is not None:
                quad = sum(diff[r] * inv[r][c] * diff[c] for r in range(3) for c in range(3))
                dist = sqrt(max(0.0, quad))
                z = [abs(diff[j]) / sqrt(cov[j][j]) for j in range(3)]
                driver = NAMES[max(range(3), key=lambda j: z[j])]
                result = AnomalyResult(dist, dist >= self.threshold, driver)
        if learn and (result is None or not result.atypical):
            self._history.append(x)
        return result
