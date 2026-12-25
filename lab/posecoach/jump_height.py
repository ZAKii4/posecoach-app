"""V2: jump height from the flight time, h = g * T^2 / 8 (ballistics, no pixel scale).

The flight is only seen once the ankle is `d` above the ground (d = flight_rise * ground_ratio
torso lengths), so the measured time T_m is short: for a parabola T_m^2 = T^2 - 8 d / g, hence
H = g * T_m^2 / 8 + d. Concept: docs/vision/V2-hauteur-saut.md.
"""

from dataclasses import dataclass
from typing import Any

from posecoach.reps import RepEvent, ankle_px, torso_px

GRAVITY = 9.80665  # m/s^2, a physical constant (not a tunable threshold)


@dataclass(frozen=True)
class JumpResult:
    flight_s: float  # corrected flight time, seconds
    height_m: float  # estimated jump height, metres


def jump_height(event: RepEvent, config: dict[str, Any]) -> JumpResult | None:
    """Height of the jump in this repetition, or None without a visible flight."""
    pixels = [(f.t, a) for f in event.features if (a := ankle_px(f)) is not None]
    if len(pixels) < 3:
        return None
    scale = torso_px(event.features[-1])  # one scale for the whole repetition
    samples = [(t, a / scale) for t, a in pixels]
    ordered = sorted(a for _, a in samples)
    ground = ordered[int(float(config["jump_height"]["ground_percentile"]) * (len(ordered) - 1))]
    limits = config["jump_squat"]
    d = float(limits["flight_rise"]) * float(limits["ground_ratio"])  # torso lengths
    rises = [(t, ground - a) for t, a in samples]  # y grows downwards: up is positive

    # Runs of consecutive images above the ground by more than d: (first, last) indices.
    runs: list[tuple[int, int]] = []
    first: int | None = None
    for i, (_, rise) in enumerate(rises):
        if rise > d and first is None:
            first = i
        if first is not None and (rise <= d or i == len(rises) - 1):
            runs.append((first, i if rise > d else i - 1))
            first = None

    best: tuple[float, float] | None = None  # (start_us, end_us) of the longest flight
    for first, last in runs:
        start = _crossing(rises, first - 1, first, d) if first > 0 else rises[first][0]
        end = _crossing(rises, last, last + 1, d) if last + 1 < len(rises) else rises[last][0]
        if best is None or end - start > best[1] - best[0]:
            best = (start, end)
    if best is None:
        return None
    measured = (best[1] - best[0]) / 1e6
    if measured <= 0:
        return None
    d_m = d * float(config["jump_height"]["torso_m"])
    flight = (measured**2 + 8 * d_m / GRAVITY) ** 0.5
    return JumpResult(flight, GRAVITY * measured**2 / 8 + d_m)


def _crossing(rises: list[tuple[int, float]], a: int, b: int, level: float) -> float:
    """Time at which the rise crosses `level` between samples a and b (linear)."""
    (ta, ra), (tb, rb) = rises[a], rises[b]
    if rb == ra:
        return float(ta)
    return ta + (level - ra) / (rb - ra) * (tb - ta)
