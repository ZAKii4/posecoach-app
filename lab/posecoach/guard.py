"""D1: skeleton guard. Two classic failures of single-image pose estimators, fixed before
any measure is taken:

1. Left/right swap of a limb. Each image is estimated on its own, so the model may call the
   left knee "right" for a few images. The guard keeps the last accepted image and, per limb
   pair (legs, arms), compares the cost of the two possible assignments (sum of the
   distances of the chain points, in torso lengths). If the crossed assignment is cheaper by
   at least `swap_ratio` and by `swap_min` torso lengths, the two chains are swapped back.
   When the limbs overlap (profile), both costs are close and nothing is changed.
2. Aberrant point (knee, ankle, elbow, wrist). Its position is predicted at constant velocity
   from its last two accepted positions. If it lands more than `residual_max` torso lengths
   from that prediction AND one of its bones (thigh, shin, upper arm, forearm) differs from its
   recent median length by more than `bone_tolerance`, it is declared not visible (v = 0):
   never moved to a guessed place. A real fast movement is smooth (small residual); a glitch is
   a spike. The bone test is also required because foreshortening changes 2D bone lengths.

Values: `guard` in config/thresholds.json. Mirror: app/lib/core/guard.dart.
Concept: docs/concepts/16-garde-squelette.md.
"""

import math
from collections import deque
from dataclasses import dataclass, field
from statistics import median
from typing import Any

from posecoach import core
from posecoach.core import Landmark, PoseFrame

# Chains swapped together: (left indices, right indices).
LIMBS = {
    "legs": ((23, 25, 27, 29, 31), (24, 26, 28, 30, 32)),
    "arms": ((11, 13, 15, 17, 19, 21), (12, 14, 16, 18, 20, 22)),
}
# (proximal, distal) bones whose length is followed.
BONES = ((23, 25), (25, 27), (24, 26), (26, 28), (11, 13), (13, 15), (12, 14), (14, 16))
# Points checked for spikes.
JOINTS = (25, 26, 27, 28, 13, 14, 15, 16)


@dataclass
class GuardReport:
    swapped: list[str] = field(default_factory=list)
    rejected: list[int] = field(default_factory=list)


class SkeletonGuard:
    def __init__(self, thresholds: dict[str, Any]) -> None:
        self.vmin = thresholds["visibility_min"]
        self.config = thresholds["guard"]
        self.reset()

    def reset(self) -> None:
        self._last: PoseFrame | None = None
        # Last two accepted (t, px) of each point, oldest first.
        self._seen: dict[int, deque[tuple[int, tuple[float, float]]]] = {}
        self._torso = 0.0
        self._bones: dict[tuple[int, int], deque[float]] = {
            b: deque(maxlen=int(self.config["bone_window"])) for b in BONES
        }

    def _px(self, frame: PoseFrame, i: int) -> tuple[float, float] | None:
        p = frame.landmarks[i]
        if not p.v >= self.vmin or not (math.isfinite(p.x) and math.isfinite(p.y)):
            return None
        return (p.x * frame.width, p.y * frame.height)

    def _chain_cost(self, now: PoseFrame, a: tuple, before: PoseFrame, b: tuple) -> float | None:
        """Mean distance between chain `a` now and chain `b` before, over points seen in both."""
        total, n = 0.0, 0
        for i, j in zip(a, b, strict=True):
            p, q = self._px(now, i), self._px(before, j)
            if p is not None and q is not None:
                total += math.dist(p, q)
                n += 1
        return None if n == 0 else total / n

    def residual(self, frame: PoseFrame, point: int) -> float | None:
        """Distance, in torso lengths, between the point and its constant-velocity prediction."""
        seen = self._seen.get(point)
        p = self._px(frame, point)
        if p is None or seen is None or len(seen) < 2 or self._torso <= 0:
            return None
        (t0, p0), (t1, p1) = seen
        if (frame.t - t1) / 1e6 > self.config["gap_s"] or t1 <= t0:
            return None
        k = (frame.t - t1) / (t1 - t0)
        guess = (p1[0] + k * (p1[0] - p0[0]), p1[1] + k * (p1[1] - p0[1]))
        return math.dist(p, guess) / self._torso

    def _bone_off(self, frame: PoseFrame, point: int) -> float:
        """Largest relative change of a bone of the point against its recent median length."""
        worst = 0.0
        for bone in BONES:
            if point not in bone:
                continue
            history = self._bones[bone]
            p, q = self._px(frame, bone[0]), self._px(frame, bone[1])
            if p is None or q is None or len(history) < history.maxlen // 2:
                continue
            ref = median(history)
            if ref > 0:
                worst = max(worst, abs(math.dist(p, q) / self._torso - ref) / ref)
        return worst

    def _is_spike(self, frame: PoseFrame, point: int) -> bool:
        r = self.residual(frame, point)
        return (
            r is not None
            and r > self.config["residual_max"]
            and self._bone_off(frame, point) > self.config["bone_tolerance"]
        )

    def update(self, frame: PoseFrame) -> tuple[PoseFrame, GuardReport]:
        report = GuardReport()
        points = list(frame.landmarks)
        torso = core.torso_points(lambda i: self._px(frame, i))
        if torso is not None:
            self._torso = max(self._torso * self.config["torso_decay"], math.dist(*torso))
        last = self._last
        if last is not None and self._torso > 0 and frame.t > last.t:
            for name, (left, right) in LIMBS.items():
                straight = [
                    self._chain_cost(frame, left, last, left),
                    self._chain_cost(frame, right, last, right),
                ]
                crossed = [
                    self._chain_cost(frame, left, last, right),
                    self._chain_cost(frame, right, last, left),
                ]
                if None in straight or None in crossed:
                    continue
                keep, swap = sum(straight) / self._torso, sum(crossed) / self._torso
                if (
                    swap * self.config["swap_ratio"] < keep
                    and keep - swap > self.config["swap_min"]
                ):
                    for i, j in zip(left, right, strict=True):
                        points[i], points[j] = points[j], points[i]
                    report.swapped.append(name)
            frame = PoseFrame(frame.t, tuple(points), frame.width, frame.height)
            for point in JOINTS:
                if self._is_spike(frame, point):
                    points[point] = Landmark(0.0, 0.0, 0.0, 0.0)
                    report.rejected.append(point)
                    # No prediction from a stale history: the next position is taken as is.
                    self._seen.pop(point, None)
            if report.rejected:
                frame = PoseFrame(frame.t, tuple(points), frame.width, frame.height)
        if self._torso > 0:
            for proximal, distal in BONES:
                p, q = self._px(frame, proximal), self._px(frame, distal)
                if p is not None and q is not None:
                    self._bones[(proximal, distal)].append(math.dist(p, q) / self._torso)
        for i in JOINTS:
            if (px := self._px(frame, i)) is not None:
                self._seen.setdefault(i, deque(maxlen=2)).append((frame.t, px))
        self._last = frame
        return frame, report
