"""Operating envelope: simulated truth, degradations, and the shape of the result."""

import math
import random
import statistics
from pathlib import Path

import pytest

from eval import operating_envelope as oe
from posecoach.core import load_thresholds
from posecoach.jump_height import GRAVITY

CONFIG = load_thresholds(Path("config/thresholds.json"))


def test_a_squat_series_has_the_announced_truth() -> None:
    pose, attempts = oe.squats(random.Random(1), "squat")
    assert len(attempts) == 8 and sum(a.counted for a in attempts) == 6
    assert sorted("".join(a.codes) for a in attempts) == [""] * 4 + ["depth"] * 2 + ["trunk"] * 2
    for a in attempts:
        times = [a.start + k * (a.end - a.start) / 400 for k in range(401)]
        assert min(pose(t)[0] for t in times) == pytest.approx(a.low, abs=0.01)
        assert (max(pose(t)[1] for t in times) > CONFIG["squat"]["trunk_max"]) == (
            "trunk" in a.codes
        )
        assert pose(a.end + 1e-6)[0] == oe.TOP


def test_the_flight_is_ballistic() -> None:
    pose, attempts = oe.jumps(random.Random(2))
    for a in attempts:
        top = max(pose(a.start + k / 1000)[2] for k in range(int(1000 * (a.end - a.start))))
        assert top == pytest.approx(a.height_m, abs=1e-4)
        assert top == pytest.approx(GRAVITY * (math.sqrt(8 * top / GRAVITY)) ** 2 / 8)


def test_true_descent_uses_the_definition_of_the_chain() -> None:
    """From 150 degrees to low + 5, shorter than the whole movement."""
    seconds = oe.chain_descent(1.0, 85.0)
    grid = [k / 1e5 for k in range(100001)]
    angle = [oe.TOP - (oe.TOP - 85) * oe.smooth(u) for u in grid]
    first = next(u for u, a in zip(grid, angle, strict=True) if a < 150)
    last = next(u for u, a in zip(grid, angle, strict=True) if a <= 90)
    assert seconds == pytest.approx(last - first, abs=1e-3)
    assert 0.4 < seconds < 0.6


@pytest.mark.parametrize("burst", [False, True])
def test_the_share_of_lost_images_is_the_one_asked(burst: bool) -> None:
    times = [k / 25 for k in range(5000)]
    gone = oe.lost(times, 0.2, burst, random.Random(3))
    assert statistics.mean(gone) == pytest.approx(0.2, abs=0.02)
    runs = "".join("x" if g else " " for g in gone).split()
    longest = max(len(r) for r in runs)
    assert longest > 10 if burst else longest <= 10


def test_the_movement_is_the_same_at_every_level() -> None:
    fast, truth = oe.film("squat", 4, 30, 0.0, False, 0.001)
    slow, same = oe.film("squat", 4, 6, 0.3, True, 0.02)
    assert truth == same
    assert len(fast) > 5 * len(slow)


@pytest.mark.parametrize("move", oe.MOVES)
def test_nominal_conditions_are_inside_the_envelope(move: str) -> None:
    result = oe.level((move, oe.NOMINAL, 4))
    assert result["count_mae"] == 0 and result["judged_right"] == 1


def test_four_images_per_second_is_outside() -> None:
    assert oe.level(("squat_rapide", {**oe.NOMINAL, "fps": 4}, 4))["count_mae"] > oe.TARGET_MAE


def test_the_limit_is_the_last_level_before_the_target_is_passed() -> None:
    results = [{"count_mae": e} for e in (0.0, 0.02, 0.3, 0.05)]
    assert oe.limit([9, 7.5, 6, 4], results, 0.1) == 7.5
    assert oe.limit([9], [{"count_mae": 0.5}], 0.1) is None


def test_figure_is_written(tmp_path: Path) -> None:
    row = {"count_mae": 0.0, "judged_right": 1.0}
    sweeps = {
        name: {"levels": [v for v, _ in levels], **{m: [row] * len(levels) for m in oe.MOVES}}
        for name, levels in oe.sweeps().items()
    }
    out = tmp_path / "sub" / "figure.png"
    oe.figure({"sweeps": sweeps, "series_per_level": 1}, out, CONFIG)
    assert out.stat().st_size > 10_000
