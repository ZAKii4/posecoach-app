"""M10: two-phase fall detection (impact, then stillness on the floor).

Images without a pose are reported with `tick`: a skeleton lost after an impact must not
cancel the alert.

Hidden fall: the pose model often loses a person while they fall, so the fast descent is never
measured. If the skeleton disappears and comes back within `hidden_max_s` of the last upright
image, with the hips `hidden_drop` torsos lower and the body lying, it counts as an impact.
"""

import math
from collections import deque
from enum import Enum
from statistics import median
from typing import Any

from posecoach import core
from posecoach.core import PoseFrame
from posecoach.features import trunk_angle


class FallState(Enum):
    NORMAL = "normal"
    IMPACT = "impact"
    CONFIRMING = "confirming"
    ALERT = "alert"
    CANCELLED = "cancelled"


class FallDetector:
    """normal -> impact (fast descent) -> confirming (lying) -> alert (still long enough)."""

    def __init__(self, thresholds: dict[str, Any]) -> None:
        self.visibility_min = thresholds["visibility_min"]
        self.config = thresholds["fall"]
        self.reset()

    def reset(self) -> None:
        self.state = FallState.NORMAL
        self._hips: deque[tuple[int, float, float]] = deque()
        self._torsos: deque[tuple[int, float]] = deque()
        self._recent_hips: deque[tuple[int, float, float]] = deque()
        self._anchor: tuple[float, float] | None = None  # where the person lies still
        self._since = 0  # start of the impact, or of the current stillness
        self._upright_since: int | None = None
        self._lost_since: int | None = None
        self._last_upright: tuple[int, float] | None = None  # time and hip height
        self._hidden_drop_t: int | None = None  # end of a gap that may have hidden a fall

    def tick(self, t: int) -> FallState:
        """An image at time `t` in which no usable pose was found."""
        if self.state is FallState.CANCELLED:
            self.state = FallState.NORMAL
        if self.state in (FallState.IMPACT, FallState.CONFIRMING):
            if self._lost_since is None:
                # Stillness already observed on the floor still counts.
                self._lost_since = self._since
            wait = self.config["confirm_s"] + self.config["lost_skeleton_extra_s"]
            if t - self._lost_since >= wait * 1e6:
                self.state = FallState.ALERT
        return self.state

    def process(self, frame: PoseFrame) -> FallState:
        def pixel(index: int) -> tuple[float, float] | None:
            point = frame.landmarks[index]
            if not point.v >= self.visibility_min:
                return None
            return (point.x * frame.width, point.y * frame.height)

        torso = core.torso_points(pixel)
        if self._hips and frame.t <= self._hips[-1][0]:
            return self.state
        if torso is None:
            return self.tick(frame.t)
        self._lost_since = None
        hip, shoulder = torso
        length = ((shoulder[0] - hip[0]) ** 2 + (shoulder[1] - hip[1]) ** 2) ** 0.5
        angle = trunk_angle(hip, shoulder)
        if angle is None:
            return self.state

        previous = self._hips[-1][0] if self._hips else frame.t
        vy = self._descent_speed(frame.t, hip, length)
        lying = self._lying(angle, [p for i in range(33) if (p := pixel(i)) is not None])
        upright = angle <= 90 - self.config["trunk_horizontal_max"]
        self._watch_gap(frame.t, frame.t - previous, hip[1], upright)
        self._step(frame.t, vy, self._smoothed(frame.t, hip), lying, upright)
        return self.state

    def _descent_speed(self, t: int, hip: tuple[float, float], length: float) -> float:
        """Downward hip speed over a short window, in torso lengths per second."""
        self._torsos.append((t, length))
        while t - self._torsos[0][0] > self.config["torso_window_s"] * 1e6:
            self._torsos.popleft()

        self._hips.append((t, *hip))
        window = self.config["velocity_window_s"] * 1e6
        while len(self._hips) > 2 and t - self._hips[1][0] >= window:
            self._hips.popleft()
        t0, _, y0 = self._hips[0]
        if (
            t == t0 or t - t0 > self.config["gap_factor"] * window
        ):  # no reference, or a gap without pose
            return 0.0
        return (hip[1] - y0) / ((t - t0) / 1e6) / self._scale()

    def _watch_gap(self, t: int, gap: int, hip_y: float, upright: bool) -> None:
        """Remember a gap after which the hips are much lower than on the last upright image."""
        if gap >= self.config["hidden_gap_s"] * 1e6 and self._last_upright is not None:
            t0, y0 = self._last_upright
            if (
                t - t0 <= self.config["hidden_max_s"] * 1e6
                and hip_y - y0 >= self.config["hidden_drop"] * self._scale()
            ):
                self._hidden_drop_t = t
        if upright:
            self._last_upright = (t, hip_y)

    def _smoothed(self, t: int, hip: tuple[float, float]) -> tuple[float, float]:
        """Median hip position: keypoint jitter must not look like movement."""
        self._recent_hips.append((t, *hip))
        while t - self._recent_hips[0][0] > self.config["still_window_s"] * 1e6:
            self._recent_hips.popleft()
        return (
            median(x for _, x, _ in self._recent_hips),
            median(y for _, _, y in self._recent_hips),
        )

    def _scale(self) -> float:
        # A torso seen end-on looks very short and would inflate every speed: the recent
        # maximum stays close to the standing length.
        return max(value for _, value in self._torsos)

    def _lying(self, angle: float, points: list[tuple[float, float]]) -> bool:
        """Trunk near horizontal and bounding box wider than tall."""
        width = max(p[0] for p in points) - min(p[0] for p in points)
        height = max(p[1] for p in points) - min(p[1] for p in points)
        horizontal = angle > 90 - self.config["trunk_horizontal_max"]
        return horizontal and width > self.config["bbox_aspect_min"] * height

    def _step(
        self, t: int, vy: float, hip: tuple[float, float], lying: bool, upright: bool
    ) -> None:
        if self.state is FallState.CANCELLED:
            self.state = FallState.NORMAL
        if self.state in (FallState.NORMAL, FallState.IMPACT) and vy >= self.config["hip_vy_min"]:
            self.state, self._since = FallState.IMPACT, t
        if self.state is FallState.NORMAL and lying and self._hidden_drop_t is not None:
            if t - self._hidden_drop_t <= self.config["impact_window_s"] * 1e6:
                self.state, self._since = FallState.IMPACT, t
            self._hidden_drop_t = None
        if self.state is FallState.IMPACT:
            if lying:
                self.state, self._since, self._upright_since = FallState.CONFIRMING, t, None
                self._anchor = None
            elif t - self._since > self.config["impact_window_s"] * 1e6:
                self.state = FallState.NORMAL
        elif self.state in (FallState.CONFIRMING, FallState.ALERT):
            if upright:
                # One noisy image must not cancel: the person has to stay upright.
                if self._upright_since is None:
                    self._upright_since = t
                if t - self._upright_since >= self.config["recover_s"] * 1e6:
                    self.state = FallState.CANCELLED
                return
            self._upright_since = None
            radius = self.config["still_radius"] * self._scale()
            if self._anchor is None:
                self._anchor = hip
            elif math.dist(hip, self._anchor) > radius:
                self._anchor, self._since = hip, t
            if t - self._since >= self.config["confirm_s"] * 1e6:
                self.state = FallState.ALERT
