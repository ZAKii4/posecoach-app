"""M0: image quality control (brightness, sharpness, framing)."""

import math
from collections.abc import Sequence
from dataclasses import dataclass
from typing import Any

import cv2
import numpy as np

from posecoach import core

# The whole body must be in the image: shoulders, hips, knees, ankles.
FRAMING_LANDMARKS = (
    core.LEFT_SHOULDER,
    core.RIGHT_SHOULDER,
    core.LEFT_HIP,
    core.RIGHT_HIP,
    core.LEFT_KNEE,
    core.RIGHT_KNEE,
    core.LEFT_ANKLE,
    core.RIGHT_ANKLE,
)


# Left-side landmark of each joint name of `framing.joints`; the right side is the next index.
JOINTS = {
    "shoulder": core.LEFT_SHOULDER,
    "elbow": 13,
    "wrist": 15,
    "hip": core.LEFT_HIP,
    "knee": core.LEFT_KNEE,
    "ankle": core.LEFT_ANKLE,
}


@dataclass(frozen=True)
class Framing:
    """What an exercise and a view need from the image, and what is lacking."""

    missing: tuple[str, ...]  # joints hidden or outside the margins, in config order
    off_centre: bool  # every missing joint is seen, but beyond the left or right margin

    @property
    def ok(self) -> bool:
        return not self.missing


def to_gray(bgr: np.ndarray) -> np.ndarray:
    """8-bit gray level of a BGR image, as OpenCV computes it (integer arithmetic)."""
    return cv2.cvtColor(bgr, cv2.COLOR_BGR2GRAY)


def brightness(gray: np.ndarray) -> float:
    """Mean gray level, from 0 (black) to 255 (white)."""
    return float(gray.mean())


def sharpness(gray: np.ndarray) -> float:
    """Variance of the Laplacian: low when the image has few sharp edges."""
    return float(cv2.Laplacian(gray, cv2.CV_64F).var())


def framing_ok(landmarks: Sequence[core.Landmark], visibility_min: float, margin: float) -> bool:
    """True if every framing landmark is visible and inside the image margins."""
    return all(
        point.v >= visibility_min
        and margin <= point.x <= 1 - margin
        and margin <= point.y <= 1 - margin
        for point in (landmarks[i] for i in FRAMING_LANDMARKS)
    )


def framing(
    landmarks: Sequence[core.Landmark], exercise: str, view: str, thresholds: dict[str, Any]
) -> Framing | None:
    """Framing for one exercise and view (M10); None when the config does not describe it.

    From the side, one complete side is enough (`framing.sides`): the far one is naturally
    hidden. The side that lacks the fewest joints is reported (ties: the left one).
    From the front, both sides are needed.
    """
    names = thresholds["framing"]["joints"].get(exercise, {}).get(view)
    if names is None:
        return None
    vmin, margin = thresholds["visibility_min"], thresholds["quality"]["framing_margin"]

    def seen(p: core.Landmark) -> bool:
        return p.v >= vmin

    def inside(p: core.Landmark) -> bool:
        return seen(p) and margin <= p.x <= 1 - margin and margin <= p.y <= 1 - margin

    lacking = [
        [(name, p) for name in names if not inside(p := landmarks[JOINTS[name] + side])]
        for side in (0, 1)
    ]
    if thresholds["framing"]["sides"][view] == 1:
        worst = min(lacking, key=len)
    else:
        worst = lacking[0] + lacking[1]
    absent = {name for name, _ in worst}
    off = bool(worst) and all(seen(p) and margin <= p.y <= 1 - margin for _, p in worst)
    return Framing(tuple(name for name in names if name in absent), off)


def subject_ratio(
    gray: np.ndarray, landmarks: Sequence[core.Landmark], visibility_min: float
) -> float | None:
    """Backlight cue: mean gray inside the box of the visible landmarks over the mean outside.

    The box spans floor(min) to ceil(max) of the pixel coordinates, clipped to the image.
    None when no landmark is visible, when the box or its outside is empty, or when the
    outside is black. Well under 1: the person is much darker than the scene (backlight).
    """
    height, width = gray.shape
    xs = [p.x * width for p in landmarks if p.v >= visibility_min]
    ys = [p.y * height for p in landmarks if p.v >= visibility_min]
    if not xs:
        return None
    x0, x1 = max(0, math.floor(min(xs))), min(width, math.ceil(max(xs)))
    y0, y1 = max(0, math.floor(min(ys))), min(height, math.ceil(max(ys)))
    inside_n = max(0, x1 - x0) * max(0, y1 - y0)
    outside_n = width * height - inside_n
    if inside_n == 0 or outside_n == 0:
        return None
    total = int(gray.sum(dtype=np.int64))
    inside = int(gray[y0:y1, x0:x1].sum(dtype=np.int64))
    outside_mean = (total - inside) / outside_n
    if outside_mean == 0:
        return None
    return (inside / inside_n) / outside_mean
