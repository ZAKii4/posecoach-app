"""V4: the ghost, a reference skeleton drawn over the current one.

Normalization by similarity: origin = hip centre, unit = torso length, so a skeleton recorded at
another distance or position can be placed on the current person (u = (x - hip) / torso, and back).
Phase matching: the reference image whose counting angle is closest to the current one, in the
descending or ascending half according to the counter state. Concept: docs/vision/V4-fantome.md.
"""

import math
from dataclasses import dataclass

from posecoach import core
from posecoach.reps import RepState

Point = tuple[float, float]


@dataclass(frozen=True)
class Normalized:
    points: list[Point | None]  # 33 points in torso lengths from the hip centre; None if hidden
    origin: Point  # hip centre, pixels
    scale: float  # torso length, pixels


@dataclass(frozen=True)
class GhostSample:
    angle: float  # counting angle of this image, degrees
    points: list[Point | None]


def normalize(frame: core.PoseFrame, visibility_min: float) -> Normalized | None:
    """None when the torso is not visible or has no length."""

    def pixel(index: int) -> Point | None:
        landmark = frame.landmarks[index]
        # `not >=` rather than `<`: a NaN visibility must not count as visible.
        if not landmark.v >= visibility_min:
            return None
        x, y = landmark.x * frame.width, landmark.y * frame.height
        return (x, y) if math.isfinite(x) and math.isfinite(y) else None

    torso = core.torso_points(pixel)
    if torso is None:
        return None
    hip, shoulder = torso
    scale = math.dist(hip, shoulder)
    if scale <= 0:
        return None
    points: list[Point | None] = []
    for index in range(len(frame.landmarks)):
        p = pixel(index)
        points.append(None if p is None else ((p[0] - hip[0]) / scale, (p[1] - hip[1]) / scale))
    return Normalized(points, (hip[0], hip[1]), scale)


def place(points: list[Point | None], origin: Point, scale: float) -> list[Point | None]:
    """Back to pixels, on a person whose hip centre is `origin` and torso length `scale`."""
    return [
        None if p is None else (origin[0] + p[0] * scale, origin[1] + p[1] * scale) for p in points
    ]


def pick(samples: list[GhostSample], angle: float, state: RepState) -> list[Point | None] | None:
    """Reference points at the same phase as the current image, or None without samples."""
    if not samples:
        return None
    bottom = min(range(len(samples)), key=lambda i: samples[i].angle)
    if state is RepState.BOTTOM:
        return samples[bottom].points
    if state is RepState.ASCENDING:
        half = range(bottom, len(samples))
    elif state is RepState.DESCENDING:
        half = range(0, bottom + 1)
    else:
        return samples[0].points
    return samples[min(half, key=lambda i: abs(samples[i].angle - angle))].points
