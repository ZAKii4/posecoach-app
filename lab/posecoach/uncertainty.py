"""R6 (D3): first-order error propagation (analytical Jacobian) for 2D joint angles.

Given three landmarks A, B (vertex), C in pixels with independent axis standard deviations
(sigma_x, sigma_y) scaled inversely with visibility `max(v, floor)`, the angle phi between
u = A - B and v = C - B has exact gradients:
  d(phi)/dA = (u_y, -u_x) / ||u||^2
  d(phi)/dC = (-v_y, v_x) / ||v||^2
  d(phi)/dB = -(d(phi)/dA + d(phi)/dC)

First-order variance:
  Var(theta) = sum_{P in {A,B,C}} ((dphi/dP_x)^2 * sigma_{P,x}^2 + (dphi/dP_y)^2 * sigma_{P,y}^2)
Returned in degrees: sigma_deg = degrees(sqrt(Var(theta))).
Mirror: app/lib/core/uncertainty.dart.
"""

from math import degrees, isfinite, sqrt
from typing import Any

from posecoach.core import PoseFrame


def angle_uncertainty_deg(
    frame: PoseFrame,
    a_idx: int,
    b_idx: int,
    c_idx: int,
    config: dict[str, Any],
) -> float | None:
    """Analytical 1-sigma uncertainty (deg) of angle ABC; None if hidden or degenerate."""
    vmin = float(config["visibility_min"])
    u_cfg = config["uncertainty"]
    noise_norm = float(u_cfg["pixel_noise_norm"])
    v_floor = float(u_cfg["visibility_floor"])

    pts = []
    for idx in (a_idx, b_idx, c_idx):
        lm = frame.landmarks[idx]
        if not (lm.v >= vmin and isfinite(lm.x) and isfinite(lm.y)):
            return None
        w = max(lm.v, v_floor)
        pts.append(
            (
                lm.x * frame.width,
                lm.y * frame.height,
                noise_norm * frame.width / w,
                noise_norm * frame.height / w,
            )
        )

    (ax, ay, sax, say), (bx, by, sbx, sby), (cx, cy, scx, scy) = pts
    ux, uy = ax - bx, ay - by
    vx, vy = cx - bx, cy - by
    u2 = ux * ux + uy * uy
    v2 = vx * vx + vy * vy
    if u2 <= 1e-9 or v2 <= 1e-9:
        return None

    gax, gay = uy / u2, -ux / u2
    gcx, gcy = -vy / v2, vx / v2
    gbx, gby = -(gax + gcx), -(gay + gcy)

    var_rad = (
        (gax * sax) ** 2
        + (gay * say) ** 2
        + (gbx * sbx) ** 2
        + (gby * sby) ** 2
        + (gcx * scx) ** 2
        + (gcy * scy) ** 2
    )
    return degrees(sqrt(var_rad))
