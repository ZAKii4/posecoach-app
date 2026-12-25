"""D1: the skeleton guard undoes left/right swaps and drops aberrant points, and leaves a clean
skeleton untouched."""

import random
from pathlib import Path

from eval.guard_benchmark import smooth_clip
from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.guard import LIMBS, SkeletonGuard

CONFIG = load_thresholds(Path(__file__).parents[1] / "config/thresholds.json")


def swap(frame: PoseFrame, limb: str) -> PoseFrame:
    points = list(frame.landmarks)
    for i, j in zip(*LIMBS[limb], strict=True):
        points[i], points[j] = points[j], points[i]
    return PoseFrame(frame.t, tuple(points), frame.width, frame.height)


def front_squat(seed: int) -> list[PoseFrame]:
    return smooth_clip(random.Random(seed), "face")


def test_a_clean_skeleton_is_never_changed() -> None:
    for seed in range(20):
        guard = SkeletonGuard(CONFIG)
        for frame in front_squat(seed):
            out, report = guard.update(frame)
            assert report.swapped == [] and report.rejected == []
            assert out.landmarks == frame.landmarks


def test_a_short_left_right_swap_is_undone() -> None:
    frames = front_squat(1)
    guard = SkeletonGuard(CONFIG)
    for k, frame in enumerate(frames):
        bad = 40 <= k < 44
        out, report = guard.update(swap(frame, "legs") if bad else frame)
        assert report.swapped == (["legs"] if bad else [])
        assert out.landmarks == frame.landmarks


def test_a_jumping_knee_is_hidden_not_moved() -> None:
    frames = front_squat(2)
    guard = SkeletonGuard(CONFIG)
    for k, frame in enumerate(frames):
        if k == 50:
            points = list(frame.landmarks)
            knee = points[25]
            points[25] = Landmark(knee.x + 0.15, knee.y - 0.05, 0.0, 0.95)
            frame = PoseFrame(frame.t, tuple(points), frame.width, frame.height)
        out, report = guard.update(frame)
        if k == 50:
            assert 25 in report.rejected
            assert out.landmarks[25].v == 0.0


def test_reset_forgets_the_past() -> None:
    guard = SkeletonGuard(CONFIG)
    frames = front_squat(3)
    guard.update(frames[0])
    guard.reset()
    _, report = guard.update(swap(frames[1], "legs"))
    assert report.swapped == []  # nothing to compare with


def test_a_rejected_point_does_not_lock_the_guard() -> None:
    frames = front_squat(4)
    guard = SkeletonGuard(CONFIG)
    for k, frame in enumerate(frames):
        if k == 60:
            points = list(frame.landmarks)
            wrist = points[15]
            points[15] = Landmark(wrist.x - 0.2, wrist.y + 0.1, 0.0, 0.95)
            frame = PoseFrame(frame.t, tuple(points), frame.width, frame.height)
        _, report = guard.update(frame)
        if k > 60:
            assert report.rejected == []
