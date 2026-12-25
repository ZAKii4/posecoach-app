"""A6: which exercise is being done? Window descriptors + softmax regression + hold.

Every `recognition.hop_s`, the last `recognition.window_s` of features give 10 descriptors
(ranges and extremes of the knee and elbow angles, trunk lean, vertical travel of the hips,
shoulders and ankles, hands-to-shoulders distance). A multinomial logistic regression
(standardized inputs, a missing descriptor replaced by the training mean, i.e. 0 once
standardized) gives one probability per label; a temperature fitted on validation people
calibrates them. The shown label changes only after the same label has led with at least
`recognition.confidence_min` for `recognition.hold_s`.
Mirror: app/lib/recognition/exercise_classifier.dart. Concept: docs/concepts/15-reconnaissance.md.
"""

import math
from collections import deque
from typing import Any

from posecoach.features import Features

DESCRIPTORS = (
    "knee_min",
    "knee_range",
    "elbow_min",
    "elbow_range",
    "hip_angle_range",
    "trunk_mean",
    "hip_y_range",
    "shoulder_y_range",
    "ankle_y_range",
    "wrist_shoulder_mean",
)


def _pair(features: Features, name: str) -> float | None:
    values = [v for side in ("l", "r") if (v := features.angles.get(f"{name}_{side}")) is not None]
    return sum(values) / len(values) if values else None


def window_descriptors(window: list[Features]) -> list[float | None]:
    """The 10 descriptors of a window; None when fewer than half the frames have the signal."""
    series = {
        "knee": [_pair(f, "knee") for f in window],
        "elbow": [_pair(f, "elbow") for f in window],
        "hip": [_pair(f, "hip") for f in window],
        "trunk": [f.angles.get("trunk") for f in window],
        "hip_y": [f.measures.get("hip_y") for f in window],
        "shoulder_y": [f.measures.get("shoulder_y") for f in window],
        "ankle_y": [f.measures.get("ankle_y") for f in window],
        "wrist": [f.measures.get("wrist_shoulder") for f in window],
    }
    known = {k: [x for x in v if x is not None] for k, v in series.items()}

    def enough(name: str) -> list[float] | None:
        values = known[name]
        return values if values and 2 * len(values) >= len(window) else None

    def stat(name: str, how: str) -> float | None:
        values = enough(name)
        if values is None:
            return None
        if how == "min":
            return min(values)
        if how == "range":
            return max(values) - min(values)
        return sum(values) / len(values)

    return [
        stat("knee", "min"),
        stat("knee", "range"),
        stat("elbow", "min"),
        stat("elbow", "range"),
        stat("hip", "range"),
        stat("trunk", "mean"),
        stat("hip_y", "range"),
        stat("shoulder_y", "range"),
        stat("ankle_y", "range"),
        stat("wrist", "mean"),
    ]


def probabilities(model: dict[str, Any], descriptors: list[float | None]) -> dict[str, float]:
    """Calibrated softmax of the linear scores; a missing descriptor counts as the mean."""
    z = [
        0.0 if v is None else (v - m) / s
        for v, m, s in zip(descriptors, model["mean"], model["scale"], strict=True)
    ]
    scores = [
        (b + sum(w * x for w, x in zip(row, z, strict=True))) / model["temperature"]
        for row, b in zip(model["coef"], model["intercept"], strict=True)
    ]
    top = max(scores)
    exps = [math.exp(s - top) for s in scores]
    total = sum(exps)
    return {label: e / total for label, e in zip(model["labels"], exps, strict=True)}


class Recognizer:
    """Streaming exercise recognition with a held decision (null until a label is held)."""

    def __init__(self, thresholds: dict[str, Any], model: dict[str, Any]) -> None:
        self.config = thresholds["recognition"]
        self.model = model
        self.reset()

    def reset(self) -> None:
        self._window: deque[Features] = deque()
        self._next_t: int | None = None
        self._candidate: str | None = None
        self._since = 0
        self.label: str | None = None
        self.probabilities: dict[str, float] | None = None

    def update(self, features: Features) -> str | None:
        t = features.t
        self._window.append(features)
        while t - self._window[0].t > self.config["window_s"] * 1e6:
            self._window.popleft()
        if self._next_t is None:
            self._next_t = self._window[0].t + round(self.config["window_s"] * 1e6)
        if t < self._next_t:
            return self.label
        self._next_t = t + round(self.config["hop_s"] * 1e6)
        self.probabilities = probabilities(self.model, window_descriptors(list(self._window)))
        best = max(self.probabilities, key=self.probabilities.get)
        if self.probabilities[best] < self.config["confidence_min"]:
            self._candidate = None
            return self.label
        if best != self._candidate:
            self._candidate, self._since = best, t
        if t - self._since >= self.config["hold_s"] * 1e6:
            self.label = best
        return self.label
