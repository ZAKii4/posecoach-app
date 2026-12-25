"""Fatigue as velocity loss (F10): VL_n = 100 * (v_best - v_n) / v_best.

v_n is the mean ascent speed of repetition n in degrees per second over the ascent proper:
from the last image within `tempo.bottom_band_deg` of the lowest angle (the still pause at the
bottom is left out) to the first image within the band of the highest angle reached afterwards.
D4 (lab/eval/ablation_velocity.py): on series with a known 35 % loss, this cut divides the
error on the velocity loss by about 3 against "lowest point to highest point", whose start
falls anywhere in the bottom pause. Concept: docs/concepts/09-fatigue.md and 20-savitzky-golay.md.
"""

from dataclasses import dataclass
from typing import Any

from posecoach.reps import COUNTING_JOINT, RepEvent, counting_angle


@dataclass(frozen=True)
class FatigueUpdate:
    speed: float  # deg/s of this repetition
    best_speed: float  # deg/s, running maximum of the series
    loss_pct: float  # 0 for the best repetition so far
    alert: bool  # loss_pct >= fatigue.vl_alert_pct


def ascent_speed(event: RepEvent, exercise: str, band_deg: float) -> float | None:
    """Mean ascent speed in deg/s, or None without a usable lowest point and rise."""
    joint = COUNTING_JOINT.get(exercise)
    if joint is None:
        return None
    samples = [(f.t, a) for f in event.features if (a := counting_angle(f, joint)) is not None]
    if len(samples) < 2:
        return None
    low = min(range(len(samples)), key=lambda i: samples[i][1])
    top = max(range(low, len(samples)), key=lambda i: samples[i][1])
    low_angle, top_angle = samples[low][1], samples[top][1]
    start = max(i for i in range(low, top + 1) if samples[i][1] <= low_angle + band_deg)
    end = next(
        (j for j in range(start + 1, top + 1) if samples[j][1] >= top_angle - band_deg), None
    )
    if end is None:
        return None
    dt = (samples[end][0] - samples[start][0]) / 1e6
    rise = samples[end][1] - samples[start][1]
    if dt <= 0 or rise <= 0:
        return None
    return rise / dt


class FatigueMonitor:
    """Feeds on counted repetitions; the best speed seen so far is the reference."""

    def __init__(self, config: dict[str, Any]) -> None:
        self.alert_pct = float(config["fatigue"]["vl_alert_pct"])
        self.band_deg = float(config["tempo"]["bottom_band_deg"])
        self.reset()

    def reset(self) -> None:
        self._best = 0.0

    def update(self, event: RepEvent, exercise: str) -> FatigueUpdate | None:
        """None for an uncounted attempt or when the speed cannot be measured."""
        if not event.counted:
            return None
        speed = ascent_speed(event, exercise, self.band_deg)
        if speed is None:
            return None
        self._best = max(self._best, speed)
        loss = 100.0 * (self._best - speed) / self._best
        return FatigueUpdate(speed, self._best, loss, loss >= self.alert_pct)
