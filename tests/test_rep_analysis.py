"""E4: speed, path and comparison of one repetition with another."""

import math
from pathlib import Path

import pytest

from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.rep_analysis import align, analyse, compare

CONFIG = load_thresholds(Path(__file__).parents[1] / "config/thresholds.json")
SHIN = THIGH = 160.0
TORSO = 180.0


def squatter(knee: float, lean: float, t: int, hidden: tuple[int, ...] = ()) -> PoseFrame:
    """Ankle at (240, 560), vertical shin; the thigh gives the knee angle, the torso leans."""
    ankle, k = (240.0, 560.0), (240.0, 560.0 - SHIN)
    bend = math.radians(180 - knee)
    hip = (k[0] - THIGH * math.sin(bend), k[1] - THIGH * math.cos(bend))
    tilt = math.radians(lean)
    shoulder = (hip[0] + TORSO * math.sin(tilt), hip[1] - TORSO * math.cos(tilt))
    at = {11: shoulder, 12: shoulder, 23: hip, 24: hip, 25: k, 26: k, 27: ankle, 28: ankle}
    return PoseFrame(
        t,
        tuple(
            Landmark(at[i][0] / 480, at[i][1] / 640, 0.0, 0.0 if i in hidden else 0.9)
            if i in at
            else Landmark(0, 0, 0, 0)
            for i in range(33)
        ),
        480,
        640,
    )


def rep(down: int, up: int, lean: float, amplitude: float = 80.0) -> list[PoseFrame]:
    """Half cosines from 170 deg: `down` then `up` images at 25 images/s."""
    shares = [(1 - math.cos(math.pi * i / down)) / 2 for i in range(down)]
    shares += [(1 + math.cos(math.pi * i / up)) / 2 for i in range(up + 1)]
    return [squatter(170 - amplitude * s, lean * s, i * 40_000) for i, s in enumerate(shares)]


def test_speed_is_negative_down_positive_up_and_close_to_the_true_peak() -> None:
    p = analyse(rep(30, 25, 30), "squat", CONFIG)
    assert p.bottom == 30
    assert p.angles[30] == pytest.approx(90, abs=1e-6)
    # Half cosine: peak = amplitude * pi / (2 T); the quadratic fit reads it 3 to 5 % low.
    assert p.speeds[p.fastest_down] == pytest.approx(-80 * math.pi / 2 / 1.2, rel=0.06)
    assert p.speeds[p.fastest_up] == pytest.approx(80 * math.pi / 2 / 1.0, rel=0.06)
    assert p.fastest_down < p.bottom < p.fastest_up


def test_path_is_in_torso_lengths_from_the_ankles() -> None:
    first = analyse(rep(30, 25, 30), "squat", CONFIG).path[0]
    bend = math.radians(10)
    assert first[0] == pytest.approx(-THIGH * math.sin(bend) / TORSO, abs=1e-6)
    assert first[1] == pytest.approx(-(SHIN + THIGH * math.cos(bend) + TORSO) / TORSO, abs=1e-6)


def test_alignment_follows_the_phase_whatever_the_tempo() -> None:
    slow, fast = (analyse(rep(d, u, 30), "squat", CONFIG) for d, u in ((40, 20), (20, 40)))
    pairs = align(slow, fast)
    assert (pairs[0], pairs[40], pairs[-1]) == (0, 20, 60)
    assert pairs[20] == 10  # half of the descent on both sides
    assert pairs[50] == 40  # half of the ascent


def test_leaning_more_shifts_the_shoulders_and_the_widest_is_at_the_bottom() -> None:
    straight, leaning = (analyse(rep(25, 25, lean), "squat", CONFIG) for lean in (20, 45))
    shifts, widest = compare(leaning, straight, list(range(51)))
    assert widest == 25
    dx = math.sin(math.radians(45)) - math.sin(math.radians(20))
    dy = math.cos(math.radians(20)) - math.cos(math.radians(45))
    assert shifts[25] == pytest.approx((dx, dy), abs=1e-6)
    same, _ = compare(straight, straight, list(range(51)))
    assert all(s == (0.0, 0.0) for s in same)


def test_hidden_points_stay_unknown() -> None:
    frames = [squatter(170 - i, 0, i * 40_000, (27, 28) if i == 5 else ()) for i in range(20)]
    p = analyse(frames, "squat", CONFIG)
    assert p.angles[5] is None and p.speeds[5] is None and p.path[5] is None
    assert compare(p, p, [None] * 20) == ([None] * 20, None)
    blind = analyse(
        [squatter(170, 0, i * 40_000, tuple(range(33))) for i in range(20)], "squat", CONFIG
    )
    assert blind.bottom is None and align(blind, p) == [None] * 20
