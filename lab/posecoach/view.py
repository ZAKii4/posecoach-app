"""V1: profile / front view from the apparent width of shoulders and hips.

r = (shoulder gap + hip gap) / 2 / torso length, all in pixels. Front view: wide gaps
(r large). Side view: the two shoulders and hips overlap (r small). Between the two
thresholds the answer is "undetermined" (None). Concept: docs/vision/V1-detection-vue.md.
"""

import math
import statistics
from collections import deque
from typing import Any

from posecoach import core


def view_ratio(frame: core.PoseFrame, visibility_min: float) -> float | None:
    """The ratio r, or None if a shoulder or hip is hidden or the torso has no length."""
    points = {}
    for name, index in (
        ("ls", core.LEFT_SHOULDER),
        ("rs", core.RIGHT_SHOULDER),
        ("lh", core.LEFT_HIP),
        ("rh", core.RIGHT_HIP),
    ):
        landmark = frame.landmarks[index]
        # `not >=` rather than `<`: a NaN visibility must not count as visible.
        if not landmark.v >= visibility_min:
            return None
        points[name] = (landmark.x * frame.width, landmark.y * frame.height)
    if not all(math.isfinite(c) for p in points.values() for c in p):
        return None

    def middle(a: tuple[float, float], b: tuple[float, float]) -> tuple[float, float]:
        return ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)

    torso = math.dist(middle(points["ls"], points["rs"]), middle(points["lh"], points["rh"]))
    if torso <= 0:
        return None
    gaps = (math.dist(points["ls"], points["rs"]) + math.dist(points["lh"], points["rh"])) / 2
    return gaps / torso


class ViewDetector:
    """Median of the last `window` ratios, once `min_samples` are available."""

    def __init__(self, config: dict[str, Any], visibility_min: float | None = None) -> None:
        limits = config["view"]
        self.profil_max = float(limits["profil_max_ratio"])
        self.face_min = float(limits["face_min_ratio"])
        self.min_samples = int(limits["min_samples"])
        self.visibility_min = float(
            config["visibility_min"] if visibility_min is None else visibility_min
        )
        self._ratios: deque[float] = deque(maxlen=int(limits["window"]))

    def reset(self) -> None:
        self._ratios.clear()

    def update(self, frame: core.PoseFrame) -> str | None:
        """ "profil", "face" or None (not enough data, or in between)."""
        ratio = view_ratio(frame, self.visibility_min)
        if ratio is not None:
            self._ratios.append(ratio)
        if len(self._ratios) < self.min_samples:
            return None
        median = statistics.median(self._ratios)
        if median <= self.profil_max:
            return "profil"
        if median >= self.face_min:
            return "face"
        return None
