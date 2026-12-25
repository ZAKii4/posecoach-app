"""Skeleton cleaning before any measure, the same in the app session and in the lab:
D1 guard (swaps undone, aberrant points hidden) then A1 stabilizer (One Euro) when
`stabilizer.exercises` lists the exercise. Mirror: the start of `SessionController.update`."""

from typing import Any

from posecoach.core import PoseFrame
from posecoach.guard import SkeletonGuard
from posecoach.stabilizer import Stabilizer


class Cleaner:
    def __init__(self, config: dict[str, Any], exercise: str) -> None:
        self.guard = SkeletonGuard(config)
        self.stabilizer = Stabilizer(config)
        self.smooth = self.stabilizer.applies_to(exercise)

    def update(self, frame: PoseFrame) -> PoseFrame:
        frame, _ = self.guard.update(frame)
        return self.stabilizer.update(frame) if self.smooth else frame
