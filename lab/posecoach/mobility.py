"""Lot 3, F9: mobility test (slow deep squats), read at the deepest image.

At the image of the lowest knee angle (mean of the visible sides): the knee angle, the shin tilt
from vertical (`shin_l` / `shin_r`, a proxy of ankle dorsiflexion, like the knee-to-wall test)
and the trunk angle. No norm is applied: none was verified for this measure from a phone.
Concept: docs/vision/F9-tests.md.
"""

from collections.abc import Sequence
from dataclasses import dataclass

from posecoach.features import Features
from posecoach.reps import counting_angle


@dataclass(frozen=True)
class Mobility:
    knee: float  # degrees, lowest
    shin: float | None  # degrees from vertical at that image
    trunk: float | None  # degrees from vertical at that image


def deepest(features: Sequence[Features]) -> Mobility | None:
    """None when no knee angle is visible."""
    best: tuple[float, Features] | None = None
    for f in features:
        knee = counting_angle(f, "knee")
        if knee is not None and (best is None or knee < best[0]):
            best = (knee, f)
    if best is None:
        return None
    knee, f = best
    return Mobility(knee, counting_angle(f, "shin"), f.angles.get("trunk"))


class MobilityMonitor:
    """Keeps the deepest of the repetitions it is given."""

    def __init__(self) -> None:
        self.best: Mobility | None = None
        self.count = 0

    def update(self, features: Sequence[Features]) -> Mobility | None:
        m = deepest(features)
        if m is not None:
            self.count += 1
            if self.best is None or m.knee < self.best.knee:
                self.best = m
        return m
