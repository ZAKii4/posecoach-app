"""Lot 3, F9: the 30-second chair stand test (CDC STEADI protocol).

Seated, arms crossed on the chest, the person stands up fully and sits down as many times as
possible in `chair_stand.duration_s` seconds, from the first image. A stand counts when the
filtered knee angle (median of `reps.median_window`) reaches `standing_min` after having been at
or below `seated_max`. When time runs out, a rise past halfway ((seated_max + standing_min) / 2)
counts. Wrists farther than `arms_max` torso lengths from the shoulder centre (filtered) mean the
arms were used: the protocol then scores 0, so the test is flagged void (the count is kept).
Invisible knees are skipped. Concept: docs/vision/F9-tests.md.
"""

from dataclasses import dataclass
from statistics import median
from typing import Any

from posecoach.features import Features
from posecoach.reps import counting_angle


@dataclass(frozen=True)
class ChairStandResult:
    stands: int
    arms_used: bool  # protocol: score 0
    finished: bool
    elapsed_s: float


class ChairStandTest:
    def __init__(self, config: dict[str, Any]) -> None:
        c = config["chair_stand"]
        self.standing_min = float(c["standing_min"])
        self.seated_max = float(c["seated_max"])
        self.duration_us = round(float(c["duration_s"]) * 1e6)
        self.arms_max = float(c["arms_max"])
        self.window = int(config["reps"]["median_window"])
        self.reset()

    def reset(self) -> None:
        self._start: int | None = None
        self._angles: list[float] = []
        self._wrists: list[float] = []
        self._state: str | None = None  # "seated", "standing" or None before the first decision
        self._last: float | None = None
        self._rising = False
        self._stands = 0
        self._arms = False
        self._finished = False
        self._elapsed = 0

    def update(self, features: Features) -> None:
        if self._finished:
            return
        if self._start is None:
            self._start = features.t
        elapsed = features.t - self._start
        if elapsed > self.duration_us:
            self.finish()
            return
        self._elapsed = elapsed
        wrist = features.measures.get("wrist_shoulder")
        if wrist is not None:
            self._wrists = [*self._wrists, wrist][-self.window :]
            if len(self._wrists) == self.window and median(self._wrists) > self.arms_max:
                self._arms = True
        angle = counting_angle(features, "knee")
        if angle is None:
            return
        self._angles = [*self._angles, angle][-self.window :]
        if len(self._angles) < self.window:
            return
        theta = median(self._angles)
        self._rising = self._last is not None and theta > self._last
        if theta >= self.standing_min:
            if self._state == "seated":
                self._stands += 1
            self._state = "standing"
        elif theta <= self.seated_max:
            self._state = "seated"
        self._last = theta

    def finish(self) -> None:
        """Time is up: a rise past halfway counts (once)."""
        if self._finished:
            return
        self._finished = True
        middle = (self.seated_max + self.standing_min) / 2
        last = self._last
        if self._state == "seated" and self._rising and last is not None and last >= middle:
            self._stands += 1

    def result(self) -> ChairStandResult:
        return ChairStandResult(self._stands, self._arms, self._finished, self._elapsed / 1e6)
