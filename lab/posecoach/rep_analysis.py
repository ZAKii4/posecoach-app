"""E4: one repetition analysed image by image, and compared with a reference repetition.

- speed: slope of the counting angle (deg/s, negative while bending), Savitzky-Golay on the
  real timestamps;
- path: shoulder centre relative to the support that does not move (ankles; wrists for dips),
  in torso lengths, x to the right and y downwards;
- align: the reference image at the same share of the descent (or of the ascent), for curves
  in time. At the same *angle* two angle curves would coincide by construction;
- compare: shift of the shoulders from the reference, on image pairs given by the caller (same
  angle in the app, like the ghost), and the image where it is the widest.

Concept: docs/vision/E4-analyse-repetition.md. Mirror: app/lib/coaching/rep_analysis.dart.
"""

import math
from dataclasses import dataclass
from typing import Any

from posecoach import core
from posecoach.core import PoseFrame
from posecoach.features import FeatureExtractor
from posecoach.reps import counting_angle
from posecoach.savgol import savgol

Pt = tuple[float, float]
JOINT = {"squat": "knee", "dips": "elbow", "jump_squat": "knee"}
SUPPORT = {"dips": (core.LEFT_WRIST, core.RIGHT_WRIST)}


@dataclass(frozen=True)
class RepProfile:
    times: list[float]  # seconds from the first image
    angles: list[float | None]
    speeds: list[float | None]
    path: list[Pt | None]
    bottom: int | None  # image of the lowest angle
    fastest_down: int | None
    fastest_up: int | None


def analyse(frames: list[PoseFrame], exercise: str, thresholds: dict[str, Any]) -> RepProfile:
    vmin = thresholds["visibility_min"]
    extractor = FeatureExtractor(vmin)
    support = SUPPORT.get(exercise, (core.LEFT_ANKLE, core.RIGHT_ANKLE))
    times, angles, path = [], [], []
    for f in frames:
        features = extractor.process(f)
        times.append((f.t - frames[0].t) / 1e6)
        angles.append(counting_angle(features, JOINT[exercise]))
        base = [f.landmarks[i] for i in support if f.landmarks[i].v >= vmin]
        x, y = features.measures["shoulder_x"], features.measures["shoulder_y"]
        if not base or x is None or y is None:
            path.append(None)
            continue
        unit = extractor.torso_length
        bx = sum(p.x for p in base) / len(base) * f.width / unit
        by = sum(p.y for p in base) / len(base) * f.height / unit
        path.append((x - bx, y - by))
    _, speeds = savgol(times, angles, int(thresholds["review"]["speed_window"]))
    seen = [i for i, a in enumerate(angles) if a is not None]
    bottom = min(seen, key=lambda i: angles[i]) if seen else None
    moving = [i for i, s in enumerate(speeds) if s is not None]
    down = min(moving, key=lambda i: speeds[i]) if moving else None
    up = max(moving, key=lambda i: speeds[i]) if moving else None
    return RepProfile(times, angles, speeds, path, bottom, down, up)


def align(rep: RepProfile, reference: RepProfile) -> list[int | None]:
    """Reference image at the same share of the descent, or of the ascent after the bottom."""
    if rep.bottom is None or reference.bottom is None:
        return [None] * len(rep.times)
    low, ref_low = rep.times[rep.bottom], reference.times[reference.bottom]
    end, ref_end = rep.times[-1], reference.times[-1]
    out: list[int | None] = []
    for t in rep.times:
        if t <= low:
            wanted = ref_low * (t / low if low > 0 else 1.0)
        else:
            wanted = ref_low + (ref_end - ref_low) * (t - low) / (end - low)
        gaps = [abs(r - wanted) for r in reference.times]
        out.append(gaps.index(min(gaps)))
    return out


def compare(
    rep: RepProfile, reference: RepProfile, pairs: list[int | None]
) -> tuple[list[Pt | None], int | None]:
    """Shift (dx, dy) of the shoulders on each image, and the image of the widest shift."""
    shifts: list[Pt | None] = []
    for i, j in enumerate(pairs):
        a = rep.path[i]
        b = None if j is None else reference.path[j]
        shifts.append(None if a is None or b is None else (a[0] - b[0], a[1] - b[1]))
    seen = [i for i, s in enumerate(shifts) if s is not None]
    return shifts, max(seen, key=lambda i: math.hypot(*shifts[i])) if seen else None
