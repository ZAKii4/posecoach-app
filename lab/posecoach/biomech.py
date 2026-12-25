"""A5: 2D biomechanics from the skeleton: centre of mass, balance over the feet, symmetry.

Centre of mass: weighted mean of the segment centres (Winter, Biomechanics and Motor Control of
Human Movement, table 4.1). A segment centre lies at `ratio` of the way from its proximal to its
distal end; `biomech.segments` gives [mass fraction, ratio] (the fractions add up to 1).
Endpoints in BlazePose points: head at the middle of the ears; trunk from the middle of the hips
to the middle of the shoulders; upper arm shoulder-elbow; forearm elbow-wrist; hand wrist-index;
thigh hip-knee; leg knee-ankle; foot ankle-foot index. Pixels, so the image ratio does not bend
the body. Any hidden endpoint: None (no segment is mirrored from the other side).
Concept: docs/concepts/12-biomecanique-2d.md.
"""

import math
from typing import Any

from posecoach.core import PoseFrame
from posecoach.features import Features

Point = tuple[float, float]
SEGMENTS: tuple[tuple[str, tuple[int, ...], tuple[int, ...]], ...] = (
    ("head", (7, 8), (7, 8)),
    ("trunk", (23, 24), (11, 12)),
    *(
        (name, (a + side,), (b + side,))
        for side in (0, 1)
        for name, a, b in (
            ("upper_arm", 11, 13),
            ("forearm", 13, 15),
            ("hand", 15, 19),
            ("thigh", 23, 25),
            ("leg", 25, 27),
            ("foot", 27, 31),
        )
    ),
)
FEET = (29, 30, 31, 32)  # heels and foot indices: the base of support seen in the image


def _pixel(frame: PoseFrame, index: int, visibility_min: float) -> Point | None:
    p = frame.landmarks[index]
    if not p.v >= visibility_min or not (math.isfinite(p.x) and math.isfinite(p.y)):
        return None
    return (p.x * frame.width, p.y * frame.height)


def _middle(frame: PoseFrame, indices: tuple[int, ...], visibility_min: float) -> Point | None:
    points = [_pixel(frame, i, visibility_min) for i in indices]
    if any(p is None for p in points):
        return None
    return (sum(p[0] for p in points) / len(points), sum(p[1] for p in points) / len(points))


def centre_of_mass(frame: PoseFrame, config: dict[str, Any]) -> Point | None:
    """Whole-body centre of mass in pixels, or None if any segment endpoint is hidden."""
    table = config["biomech"]["segments"]
    vmin = config["visibility_min"]
    x = y = 0.0
    for name, proximal, distal in SEGMENTS:
        start, end = _middle(frame, proximal, vmin), _middle(frame, distal, vmin)
        if start is None or end is None:
            return None
        mass, ratio = table[name]
        x += mass * (start[0] + ratio * (end[0] - start[0]))
        y += mass * (start[1] + ratio * (end[1] - start[1]))
    return (x, y)


def base_ratio(frame: PoseFrame, com: Point, visibility_min: float) -> float | None:
    """Horizontal position of the centre of mass over the feet: 0 in the middle of the base,
    +-1 on its edges, beyond 1 outside (a balance indicator). None if a foot point is hidden."""
    feet = [_pixel(frame, i, visibility_min) for i in FEET]
    if any(p is None for p in feet):
        return None
    lo, hi = min(p[0] for p in feet), max(p[0] for p in feet)
    if hi <= lo:
        return None
    return (com[0] - (lo + hi) / 2) / ((hi - lo) / 2)


def tilt_deg(frame: PoseFrame, left: int, right: int, visibility_min: float) -> float | None:
    """Angle of the left-right line from horizontal, positive when the right point is lower
    (image y points down). Pelvis: 23, 24; shoulders: 11, 12."""
    a, b = _pixel(frame, left, visibility_min), _pixel(frame, right, visibility_min)
    if a is None or b is None:
        return None
    return math.degrees(math.atan2(b[1] - a[1], abs(b[0] - a[0])))


def knee_difference(features: Features) -> float | None:
    """|left - right| knee angle (front view symmetry), None unless both knees are seen."""
    left, right = features.angles.get("knee_l"), features.angles.get("knee_r")
    return None if left is None or right is None else abs(left - right)
