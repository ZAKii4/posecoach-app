"""R2: touchless gesture control from the skeleton alone (PoseFrame).

Raising both wrists clearly above the head for `gesture.hold_s` seconds triggers a hands-free
action (e.g. ending a session from 3 m away without walking to the phone).

Geometry (pixels, y downward):
- head reference y: nose (0) if visible, else mean of visible ears (7, 8), else shoulder mid-point;
- scale: torso length from `core.torso_points` (hips to shoulders);
- active when both wrists (15, 16) are visible and above `head_y - head_margin * torso_length`.
A gap longer than `gesture.gap_s` or a lowered hand resets progress; after firing, the detector
waits `gesture.cooldown_s` before it can fire again.
Mirror: app/lib/core/gesture.dart.
"""

from dataclasses import dataclass
from math import hypot, isfinite
from typing import Any

from posecoach.core import PoseFrame, torso_points


@dataclass(frozen=True)
class GestureUpdate:
    active: bool
    progress: float  # 0.0 to 1.0
    triggered: bool


def _pixel(frame: PoseFrame, index: int, vmin: float) -> tuple[float, float] | None:
    p = frame.landmarks[index]
    if not (p.v >= vmin and isfinite(p.x) and isfinite(p.y)):
        return None
    return p.x * frame.width, p.y * frame.height


def is_hands_up(frame: PoseFrame, vmin: float, head_margin: float) -> bool:
    """True when both wrists are visible and above the head by `head_margin` torso lengths."""
    pts = {i: p for i in (0, 7, 8, 11, 12, 15, 16, 23, 24) if (p := _pixel(frame, i, vmin))}
    if 15 not in pts or 16 not in pts:
        return False
    torso = torso_points(pts.get)
    if torso is None:
        return False
    hip, shoulder = torso
    torso_len = hypot(shoulder[0] - hip[0], shoulder[1] - hip[1])
    if torso_len <= 1e-6:
        return False
    if 0 in pts:
        head_y = pts[0][1]
    elif 7 in pts or 8 in pts:
        ears = [pts[i][1] for i in (7, 8) if i in pts]
        head_y = sum(ears) / len(ears)
    else:
        head_y = shoulder[1]
    limit_y = head_y - head_margin * torso_len
    return pts[15][1] < limit_y and pts[16][1] < limit_y


class HandsUpDetector:
    """Stateful hold detector for the hands-up touchless gesture."""

    def __init__(self, config: dict[str, Any]) -> None:
        g = config["gesture"]
        self.vmin = float(config["visibility_min"])
        self.hold_s = float(g["hold_s"])
        self.head_margin = float(g["head_margin"])
        self.gap_s = float(g["gap_s"])
        self.cooldown_s = float(g["cooldown_s"])
        self._start_t: float | None = None
        self._last_t: float | None = None
        self._cooldown_until: float = -1e18

    def reset(self) -> None:
        self._start_t = None
        self._last_t = None

    def update(self, frame: PoseFrame | None, t_us: int | None = None) -> GestureUpdate:
        """Process one frame (or None if pose is lost) at timestamp `t_us`."""
        t = frame.t if t_us is None and frame is not None else t_us
        if t is None:
            self.reset()
            return GestureUpdate(False, 0.0, False)
        now = t / 1_000_000.0
        if self._last_t is not None and (now <= self._last_t or now - self._last_t > self.gap_s):
            self._start_t = None
        self._last_t = now
        if now < self._cooldown_until or frame is None:
            self._start_t = None
            return GestureUpdate(False, 0.0, False)
        if not is_hands_up(frame, self.vmin, self.head_margin):
            self._start_t = None
            return GestureUpdate(False, 0.0, False)
        if self._start_t is None:
            self._start_t = now
            return GestureUpdate(True, 0.0, False)
        elapsed = now - self._start_t
        progress = min(1.0, max(0.0, elapsed / self.hold_s)) if self.hold_s > 0 else 1.0
        if elapsed >= self.hold_s:
            self._start_t = None
            self._cooldown_until = now + self.cooldown_s
            return GestureUpdate(True, 1.0, True)
        return GestureUpdate(True, progress, False)
