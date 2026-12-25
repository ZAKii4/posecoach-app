"""Shared types and helpers (Python mirror of `app/lib/core`)."""

import json
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any

# BlazePose landmark indices used by the modules (design document, section 3.1).
LEFT_SHOULDER, RIGHT_SHOULDER = 11, 12
LEFT_ELBOW, RIGHT_ELBOW = 13, 14
LEFT_WRIST, RIGHT_WRIST = 15, 16
LEFT_HIP, RIGHT_HIP = 23, 24
LEFT_KNEE, RIGHT_KNEE = 25, 26
LEFT_ANKLE, RIGHT_ANKLE = 27, 28
LANDMARK_COUNT = 33


@dataclass(frozen=True)
class Landmark:
    """One keypoint: x, y in [0, 1] of the image (y downwards), relative z, visibility."""

    x: float
    y: float
    z: float
    v: float


@dataclass(frozen=True)
class FrameQuality:
    """Output of M0."""

    brightness: float
    sharpness: float
    framing_ok: bool


@dataclass(frozen=True)
class PoseFrame:
    """Skeleton of one image; the only input of the modules after M1."""

    t: int  # microseconds since the start of the session
    landmarks: tuple[Landmark, ...]  # 33 points, BlazePose order
    width: int
    height: int
    quality: FrameQuality | None = None


def torso_points(
    pixel: Callable[[int], Sequence[float] | None],
) -> tuple[tuple[float, ...], tuple[float, ...]] | None:
    """Hip and shoulder centres; `pixel` returns None for a hidden point.

    Midpoints when both sides are visible. In side view, one side hides the other: the
    hip and shoulder of the same side are then used (never a mix of left and right).
    """
    sides = []
    for hip_index, shoulder_index in ((LEFT_HIP, LEFT_SHOULDER), (RIGHT_HIP, RIGHT_SHOULDER)):
        hip, shoulder = pixel(hip_index), pixel(shoulder_index)
        if hip is not None and shoulder is not None:
            sides.append((hip, shoulder))
    if not sides:
        return None
    hip, shoulder = (
        tuple(sum(values) / len(sides) for values in zip(*points, strict=True))
        for points in zip(*sides, strict=True)
    )
    return hip, shoulder


def load_thresholds(path: Path) -> dict[str, Any]:
    """Load and validate the thresholds file shared by Python and Dart.

    Raises:
        ValueError: if `version` or `visibility_min` is missing,
            or if `visibility_min` is outside [0, 1].
    """
    thresholds = json.loads(path.read_text(encoding="utf-8"))

    for key in ("version", "visibility_min"):
        if key not in thresholds:
            raise ValueError(f"missing key: {key}")

    visibility_min = thresholds["visibility_min"]
    if not 0 <= visibility_min <= 1:
        raise ValueError(f"visibility_min must be in [0, 1], got {visibility_min}")

    return thresholds
