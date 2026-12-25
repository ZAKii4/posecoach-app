"""V3: regularity score of a repetition, by DTW against the medoid of the earlier ones.

Each counted repetition gives a curve (the counting angle in degrees), resampled to a fixed
number of points. The reference is the medoid of the earlier curves (the one with the smallest
total DTW distance to the others), so one aberrant repetition cannot become the reference.
score = 100 * exp(-normalized_distance / scale_deg). It measures regularity, not technique.
Concept: docs/vision/V3-note-dtw.md.
"""

import math
from dataclasses import dataclass
from typing import Any

from posecoach.dtw import dtw, score
from posecoach.reps import COUNTING_JOINT, RepEvent, counting_angle


@dataclass(frozen=True)
class RepQuality:
    score: float  # in (0, 100]
    distance: float  # mean DTW cost per aligned pair, degrees


def curve(event: RepEvent, exercise: str) -> list[float]:
    """Counting angle of each image of the repetition, hidden images skipped."""
    joint = COUNTING_JOINT.get(exercise)
    if joint is None:
        return []
    return [a for f in event.features if (a := counting_angle(f, joint)) is not None]


def resample(values: list[float], points: int) -> list[float]:
    """`points` values by linear interpolation over the index axis (ends kept)."""
    if len(values) == 1:
        return [values[0]] * points
    out = []
    for i in range(points):
        x = i * (len(values) - 1) / (points - 1)
        low = min(int(x), len(values) - 2)
        out.append(values[low] + (values[low + 1] - values[low]) * (x - low))
    return out


class RepQualityMonitor:
    def __init__(self, config: dict[str, Any]) -> None:
        limits = config["rep_quality"]
        self.points = int(limits["points"])
        self.band = max(1, math.ceil(float(limits["band_ratio"]) * self.points))
        self.scale = float(limits["scale_deg"])
        self.min_reference = int(limits["min_reference"])
        self.reset()

    def reset(self) -> None:
        self._curves: list[list[float]] = []
        self._pairs: list[list[float]] = []  # pairs[i][j] for j < i

    def _distance(self, i: int, j: int) -> float:
        return self._pairs[i][j] if j < i else self._pairs[j][i]

    def update(self, event: RepEvent, exercise: str) -> RepQuality | None:
        """None for an uncounted attempt, an unreadable curve, or without enough references."""
        if not event.counted:
            return None
        return self.update_curve(curve(event, exercise))

    def update_curve(self, values: list[float]) -> RepQuality | None:
        """Same as `update` for a ready curve of a counted repetition."""
        if len(values) < 2:
            return None
        new = resample(values, self.points)
        earlier = len(self._curves)
        distances = [dtw(new, old, self.band).normalized for old in self._curves]
        result = None
        if earlier >= self.min_reference:
            medoid = min(
                range(earlier),
                key=lambda i: sum(self._distance(i, j) for j in range(earlier) if j != i),
            )
            distance = distances[medoid]
            result = RepQuality(score(distance, self.scale), distance)
        self._curves.append(new)
        self._pairs.append(distances)
        return result
