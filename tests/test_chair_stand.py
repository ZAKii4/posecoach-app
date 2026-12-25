"""Tests for lab/posecoach/chair_stand.py: the 30-second chair stand test (CDC STEADI)."""

from pathlib import Path

from posecoach.chair_stand import ChairStandTest
from posecoach.core import load_thresholds
from posecoach.features import Features

ROOT = Path(__file__).resolve().parents[1]
CONFIG = load_thresholds(ROOT / "config" / "thresholds.json")
STEP = 100_000  # 10 images per second


def feature(t: int, knee: float | None, wrists: float | None = 0.3) -> Features:
    angles = {} if knee is None else {"knee_l": knee, "knee_r": knee}
    return Features(t, angles, {}, {"wrist_shoulder": wrists})


def run(angles: list[float | None], wrists: float | None = 0.3, start: int = 0) -> ChairStandTest:
    test = ChairStandTest(CONFIG)
    for i, a in enumerate(angles):
        test.update(feature(start + i * STEP, a, wrists))
    return test


def stands(n: int) -> list[float]:
    """Seated (90) 1 s, then n stands of 2 s each (up to 170 and back)."""
    one = [90 + 80 * k / 10 for k in range(10)] + [170 - 80 * k / 10 for k in range(10)]
    return [90.0] * 10 + one * n + [90.0] * 5


def test_counts_each_full_stand() -> None:
    result = run(stands(5)).result()
    assert result.stands == 5 and not result.arms_used and not result.finished


def test_nothing_is_counted_after_30_seconds() -> None:
    # 20 stands of 2 s = 40 s. Stand k (from 0) is seen at 2 + 2k s (median of 3: one image
    # late), so k = 0..14 are within the 30 s: 15 stands.
    result = run(stands(20)).result()
    assert result.finished
    assert result.stands == 15


def test_over_halfway_up_when_time_runs_out_counts() -> None:
    # 1 s seated + 14 stands = images 0..289; seated until 29.5 s, then rising until 30.0 s.
    base = stands(14)[:-5] + [90.0] * 6
    # Filtered angle at 30.0 s: median(130, 140, 150) = 140, above the midpoint (110 + 160) / 2.
    rising = base + [110.0, 120.0, 130.0, 140.0, 150.0] + [165.0] * 5
    assert run(rising).result().stands == 15
    # median(110, 115, 120) = 115: below the midpoint, not counted; standing after 30 s neither.
    slow = base + [100.0, 105.0, 110.0, 115.0, 120.0] + [165.0] * 5
    assert run(slow).result().stands == 14


def test_using_the_arms_voids_the_test() -> None:
    result = run(stands(3), wrists=1.0).result()
    assert result.arms_used and result.stands == 3  # the count is kept, flagged as void


def test_starting_standing_does_not_count_a_stand() -> None:
    angles = [170.0] * 10 + [170 - 8 * k for k in range(11)] + stands(1)
    assert run(angles).result().stands == 1


def test_invisible_knees_are_skipped() -> None:
    angles = stands(2)
    angles[15:18] = [None, None, None]
    assert run(angles).result().stands == 2


def test_the_clock_starts_at_the_first_image() -> None:
    assert run(stands(1), start=5_000_000).result().elapsed_s < 30
