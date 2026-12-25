"""R2: touchless hands-up gesture control tests."""

from pathlib import Path

import pytest

from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.gesture import HandsUpDetector, is_hands_up

CONFIG = load_thresholds(Path(__file__).parents[1] / "config/thresholds.json")


def pose(
    t_us: int,
    *,
    wrist_l_y: float = 0.6,
    wrist_r_y: float = 0.6,
    wrist_v: float = 0.9,
) -> PoseFrame:
    pts = [Landmark(0.5, 0.5, 0.0, 0.0)] * 33
    # Standing body: nose 0.20, shoulders 0.30, hips 0.55 (torso = 0.25)
    pts[0] = Landmark(0.5, 0.20, 0.0, 0.95)
    pts[11] = Landmark(0.45, 0.30, 0.0, 0.95)
    pts[12] = Landmark(0.55, 0.30, 0.0, 0.95)
    pts[23] = Landmark(0.46, 0.55, 0.0, 0.95)
    pts[24] = Landmark(0.54, 0.55, 0.0, 0.95)
    pts[15] = Landmark(0.42, wrist_l_y, 0.0, wrist_v)
    pts[16] = Landmark(0.58, wrist_r_y, 0.0, wrist_v)
    return PoseFrame(t_us, tuple(pts), 480, 640)


def test_hands_up_requires_both_wrists_above_head_margin() -> None:
    # nose = 0.20, torso = 0.25, margin = 0.15 => limit = 0.20 - 0.0375 = 0.1625
    assert is_hands_up(pose(0, wrist_l_y=0.10, wrist_r_y=0.10), 0.5, 0.15)
    assert not is_hands_up(pose(0, wrist_l_y=0.10, wrist_r_y=0.25), 0.5, 0.15)
    assert not is_hands_up(pose(0, wrist_l_y=0.10, wrist_r_y=0.10, wrist_v=0.2), 0.5, 0.15)


def test_hold_triggers_once_then_respects_cooldown() -> None:
    d = HandsUpDetector(CONFIG)
    step = 100_000  # 0.1 s
    triggered_at = []
    for k in range(30):  # 3.0 s
        u = d.update(pose(k * step, wrist_l_y=0.08, wrist_r_y=0.08))
        if u.triggered:
            triggered_at.append(k * 0.1)
    assert len(triggered_at) == 1
    assert triggered_at[0] == pytest.approx(1.5, abs=0.05)


def test_brief_raise_or_gap_resets_progress() -> None:
    d = HandsUpDetector(CONFIG)
    u1 = d.update(pose(0, wrist_l_y=0.08, wrist_r_y=0.08))
    u2 = d.update(pose(500_000, wrist_l_y=0.08, wrist_r_y=0.08))
    assert u1.active and u2.progress == pytest.approx(0.5 / 1.5)
    # Gap > 0.5 s resets
    u3 = d.update(pose(1_200_000, wrist_l_y=0.08, wrist_r_y=0.08))
    assert u3.active and u3.progress == 0.0 and not u3.triggered
    # Lowered hands reset
    u4 = d.update(pose(1_300_000, wrist_l_y=0.50, wrist_r_y=0.50))
    assert not u4.active and u4.progress == 0.0
