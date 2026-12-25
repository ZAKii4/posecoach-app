"""M5: repetition counting with a state machine and two thresholds (hysteresis)."""

import math
from collections import deque
from dataclasses import dataclass
from enum import Enum
from statistics import median
from typing import Any

from posecoach.features import Features

COUNTING_JOINT = {"squat": "knee", "dips": "elbow"}
SHALLOW_ERROR = {"squat": "depth", "dips": "rom_bottom"}  # closed codes of the requirements


class RepState(Enum):
    UP = "up"
    DESCENDING = "descending"
    BOTTOM = "bottom"
    ASCENDING = "ascending"
    AIRBORNE = "airborne"  # jump squat only


@dataclass(frozen=True)
class RepEvent:
    """End of an attempt."""

    index: int  # number of counted reps so far
    start_t: int
    end_t: int
    counted: bool
    errors: tuple[str, ...]
    features: tuple[Features, ...]


def counting_angle(features: Features, joint: str) -> float | None:
    """Mean of the visible sides, None if neither is visible."""
    sides = [features.angles.get(f"{joint}_{side}") for side in ("l", "r")]
    visible = [angle for angle in sides if angle is not None and math.isfinite(angle)]
    return sum(visible) / len(visible) if visible else None


def ankle_px(features: Features) -> float | None:
    """Height of the ankles in pixels (y down). `ankle_y` is divided by the longest torso seen
    so far, which grows: two images can only be compared once brought to the same scale."""
    ankle = features.measures.get("ankle_y")
    return None if ankle is None else ankle * torso_px(features)


def torso_px(features: Features) -> float:
    return features.measures.get("torso_px") or 1.0


class RepCounter:
    """State machine UP -> DESCENDING -> BOTTOM -> ASCENDING -> UP with hysteresis.

    The input angle is the mean of the visible sides. The machine reads theta, the median
    of the last median_window usable angles (no decision until that many are available),
    so that isolated aberrant frames are ignored (delay: (median_window - 1) / 2 frames).

    With U = angle_up, D = angle_down, h = hysteresis_margin,
    P = D + partial_extension_ratio * (U - D):

    - armed once theta >= U - h; an attempt starts when theta < U - h;
    - BOTTOM when theta <= D, left when theta > D + h;
    - it ends when theta >= U, or when theta stayed >= U - h for top_hold_s (no lockout);
      it counts if BOTTOM was reached. A held attempt that never went below P is dropped;
    - if, while rising, the peak reached P and theta comes back to D, the rep is closed and
      counted, and the next one starts at BOTTOM (that frame belongs to both);
    - errors: SHALLOW_ERROR if not counted; `rom_top` for dips ended below U;
    - events shorter than min_rep_s are dropped silently;
    - without a usable angle for more than max_gap_s, or if the exercise changes, the
      attempt is dropped, the count is kept and the counter must be armed again.
    """

    def __init__(self, config: dict[str, Any]) -> None:
        window = config["reps"]["median_window"]
        if not isinstance(window, int) or window < 1 or window % 2 == 0:
            raise ValueError(f"median_window must be a positive odd integer, got {window!r}")
        self.config = config
        self.reset()

    def reset(self) -> None:
        self.count = 0
        self._exercise: str | None = None
        self._drop_attempt()

    def _drop_attempt(self) -> None:
        self.state = RepState.UP
        self._armed = False
        self._frames: list[Features] = []
        self._peak = 0.0
        self._lowest = 0.0
        self._near_top_since: int | None = None
        self._recent: deque[float] = deque(maxlen=self.config["reps"]["median_window"])
        self._last_seen: int | None = None  # time of the last usable angle, microseconds
        # Jump squat: ankle height on the ground (pixels) and flight of this attempt.
        self._ground: deque[float] = deque(maxlen=self.config["reps"]["median_window"])
        self._flew = False
        self._landed_t = 0
        self._off_ground_since: int | None = None

    def update(self, features: Features, exercise: str) -> RepEvent | None:
        if exercise not in (*COUNTING_JOINT, "jump_squat"):
            raise NotImplementedError(f"counting not implemented for {exercise}")
        if exercise != self._exercise:
            self._drop_attempt()
            self._exercise = exercise
        limits = self.config[exercise]
        rules = self.config["reps"]
        up, down, margin = limits["angle_up"], limits["angle_down"], rules["hysteresis_margin"]
        raw = counting_angle(features, COUNTING_JOINT.get(exercise, "knee"))

        if self._last_seen is not None and features.t - self._last_seen > rules["max_gap_s"] * 1e6:
            self._drop_attempt()
        if self.state is not RepState.UP:
            self._frames.append(features)
        if raw is None:
            return None
        self._last_seen = features.t
        self._recent.append(raw)
        if len(self._recent) < rules["median_window"]:
            return None
        angle = median(self._recent)
        if exercise == "jump_squat":
            return self._update_jump(features, angle, limits, margin)

        if self.state is RepState.UP:
            if angle >= up - margin:
                self._armed = True
                return None
            if not self._armed:
                return None
            self.state = RepState.DESCENDING
            self._frames = [features]
            self._lowest = angle
            self._near_top_since = None

        self._lowest = min(self._lowest, angle)
        partial = down + rules["partial_extension_ratio"] * (up - down)
        top_error = ("rom_top",) if exercise == "dips" else ()

        if self.state is RepState.DESCENDING and angle <= down:
            self.state = RepState.BOTTOM
        elif self.state is RepState.BOTTOM and angle > down + margin:
            self.state = RepState.ASCENDING
            self._peak = angle
        elif self.state is RepState.ASCENDING:
            self._peak = max(self._peak, angle)
            if angle <= down and self._peak >= partial:
                event = self._close(features.t, True, top_error)
                self.state = RepState.BOTTOM
                self._frames = [features]
                self._near_top_since = None
                return event

        if angle < up - margin:
            self._near_top_since = None
        elif self._near_top_since is None:
            self._near_top_since = features.t

        locked = angle >= up
        held = (
            self._near_top_since is not None
            and features.t - self._near_top_since >= rules["top_hold_s"] * 1e6
        )
        if not locked and not held:
            return None
        counted = self.state is not RepState.DESCENDING
        self.state = RepState.UP
        if not counted and not locked and self._lowest >= partial:
            return None  # a wobble near the top, not an attempt
        if not counted:
            return self._close(features.t, False, (SHALLOW_ERROR[exercise],))
        return self._close(features.t, True, () if locked else top_error)

    def _update_jump(
        self, features: Features, angle: float, limits: dict[str, Any], margin: float
    ) -> RepEvent | None:
        """A jump is preparation, flight, landing: only flight makes it count.

        The knees bend again to absorb the landing, so flexions cannot be counted.
        """
        up, down = limits["angle_up"], limits["angle_down"]
        ankle = ankle_px(features)
        rise = None
        if ankle is not None and self._ground:
            rise = (median(self._ground) - ankle) / torso_px(features)  # y grows downwards

        # Nobody flies that long: the person or the phone has moved, the ground is elsewhere.
        if rise is not None and rise >= limits["flight_rise"] * limits["ground_ratio"]:
            if self._off_ground_since is None:
                self._off_ground_since = features.t
            elif features.t - self._off_ground_since > limits["max_flight_s"] * 1e6:
                self._drop_attempt()
                return None
        elif rise is not None:
            self._off_ground_since = None

        if rise is not None and rise > limits["flight_rise"]:
            if self.state is not RepState.UP:
                self.state, self._flew = RepState.AIRBORNE, True
                self._near_top_since = None
            return None
        if ankle is not None and (
            rise is None or rise < limits["flight_rise"] * limits["ground_ratio"]
        ):
            self._ground.append(ankle)
        elif self.state is RepState.AIRBORNE:
            return None  # not clearly landed yet

        if self.state is RepState.UP:
            if angle >= up - margin:
                self._armed = True
            elif self._armed:
                self.state = RepState.DESCENDING
                self._frames = [features]
                self._lowest, self._flew, self._near_top_since = angle, False, None
            return None
        if self.state is RepState.AIRBORNE:
            self.state = RepState.ASCENDING  # landed
            self._landed_t = features.t
        elif not self._flew:
            self._lowest = min(self._lowest, angle)  # depth of the preparation only

        if angle < up - margin:
            self._near_top_since = None
            return None
        if self._near_top_since is None:
            self._near_top_since = features.t
        held = features.t - self._near_top_since >= self.config["reps"]["top_hold_s"] * 1e6
        # Without flight, wait: the knees are straight again just before take-off.
        # After a flight, give the knees time to bend and absorb the landing.
        absorbed = features.t - self._landed_t >= self.config["reps"]["landing_s"] * 1e6
        if not held and not (self._flew and absorbed and angle >= up):
            return None
        self.state = RepState.UP
        if not self._flew:
            return None
        return self._close(features.t, True, ("depth",) if self._lowest > down else ())

    def _close(self, end_t: int, counted: bool, errors: tuple[str, ...]) -> RepEvent | None:
        start_t = self._frames[0].t
        if end_t - start_t < self.config["reps"]["min_rep_s"] * 1e6:
            return None
        self.count += counted
        return RepEvent(self.count, start_t, end_t, counted, errors, tuple(self._frames))
