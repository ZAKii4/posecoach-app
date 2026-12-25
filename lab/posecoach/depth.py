"""D2: a joint angle in 3D from one camera, by foreshortening (Taylor, CVIU 2000).

Under (scaled) orthographic projection, a bone of true length L whose image is l long has a
depth difference |dz| = sqrt(L^2 - l^2) between its ends. L is taken on the still standing
start of a recording (protocol: 2 s still), when thighs and shins are vertical, hence parallel
to the image plane: there l = L. The sign of dz is the classic ambiguity of the method; for a
leg moving in its sagittal plane, the depth of each bone is proportional to its horizontal image
component (dz = -tan(yaw) * u), so it takes the sign of u, and a joint angle does not depend on
the common sign.

Concept: docs/concepts/22-reconstruction-3d-taylor.md. Study: lab/eval/monocular_3d.py.
"""

import math
from statistics import median

Point2 = tuple[float, float]
Point3 = tuple[float, float, float]


def angle_3d(a: Point3, b: Point3, c: Point3) -> float | None:
    """Angle ABC in degrees, in 3D; None for a zero-length segment."""
    u = (a[0] - b[0], a[1] - b[1], a[2] - b[2])
    w = (c[0] - b[0], c[1] - b[1], c[2] - b[2])
    norms = math.sqrt(sum(x * x for x in u)) * math.sqrt(sum(x * x for x in w))
    if norms == 0 or not math.isfinite(norms):
        return None
    cosine = sum(x * y for x, y in zip(u, w, strict=True)) / norms
    return math.degrees(math.acos(max(-1.0, min(1.0, cosine))))


def bone_length(lengths: list[float]) -> float | None:
    """True length of a bone in pixels: median of its image lengths while standing still."""
    return median(lengths) if lengths else None


def lift(u: float, v: float, length: float) -> float:
    """Signed depth of the image vector (u, v) of a bone of true length `length`.

    Zero when the image is as long as the bone or longer (noise); sign: that of u.
    """
    depth = math.sqrt(max(length * length - (u * u + v * v), 0.0))
    return math.copysign(depth, u) if u != 0 else 0.0


def taylor_angle(
    a: Point2, b: Point2, c: Point2, length_ab: float, length_cb: float
) -> float | None:
    """Angle ABC in 3D, rebuilt from the image points and the true lengths of BA and BC."""
    ua, va = a[0] - b[0], a[1] - b[1]
    uc, vc = c[0] - b[0], c[1] - b[1]
    return angle_3d(
        (ua, va, lift(ua, va, length_ab)),
        (0.0, 0.0, 0.0),
        (uc, vc, lift(uc, vc, length_cb)),
    )
