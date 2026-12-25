"""Posture rules (specification, M6)."""

from pathlib import Path

import pytest

from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.features import FeatureExtractor, Features
from posecoach.form import FormChecker

THRESHOLDS = load_thresholds(Path("config/thresholds.json"))


def rep(n: int = 9, **series: list) -> list[Features]:
    """One Features per image from named series (angles `knee`, ... or measures)."""
    measures = ("ankle_y", "knee_ankle_ratio")
    out = []
    for i in range(n):
        angles = {"trunk": series.get("trunk", [0] * n)[i]}
        for joint in ("knee", "elbow"):
            value = series.get(joint, [170] * n)[i]
            angles |= {f"{joint}_l": value, f"{joint}_r": value}
        values = {name: series.get(name, [None] * n)[i] for name in measures}
        out.append(Features(i * 100_000, angles, {}, values))
    return out


DEEP = [170, 140, 110, 90, 90, 90, 120, 150, 170]
SHALLOW = [170, 150, 130, 125, 125, 125, 135, 150, 170]
LEANING = [0, 20, 50, 60, 60, 60, 40, 20, 0]


def check(view: str, exercise: str = "squat", **series: list) -> list[str]:
    return FormChecker(THRESHOLDS, view).check(rep(**series), exercise)


def test_good_squat_has_no_error() -> None:
    assert check("profil", knee=DEEP) == []


def test_shallow_squat() -> None:
    assert check("profil", knee=SHALLOW) == ["depth"]


def test_trunk_is_judged_in_side_view_only() -> None:
    assert check("profil", knee=DEEP, trunk=LEANING) == ["trunk"]
    assert check("face", knee=DEEP, trunk=LEANING) == []


def test_one_aberrant_image_raises_nothing() -> None:
    assert check("profil", knee=DEEP, trunk=[0, 0, 0, 80, 0, 0, 0, 0, 0]) == []


@pytest.mark.parametrize(("view", "expected"), [("face", ["knees_in"]), ("profil", [])])
def test_knees_in_is_judged_in_front_view_only(view: str, expected: list) -> None:
    ratio = [1.1, 1.0, 0.8, 0.6, 0.6, 0.6, 0.8, 1.0, 1.1]
    assert check(view, knee=DEEP, knee_ankle_ratio=ratio) == expected


def test_dips_range_of_motion() -> None:
    assert check("profil", "dips", elbow=SHALLOW) == ["rom_bottom"]
    short_top = [150, 130, 110, 80, 80, 80, 110, 130, 140]
    assert check("profil", "dips", elbow=short_top) == ["rom_top"]


def test_stiff_landing() -> None:
    ankle = [3.0, 3.0, 3.0, 2.6, 2.5, 2.6, 3.0, 3.0, 3.0]
    stiff = [170, 100, 100, 175, 175, 175, 170, 165, 170]
    soft = [170, 100, 100, 175, 175, 175, 120, 120, 170]
    assert check("profil", "jump_squat", knee=stiff, ankle_y=ankle) == ["landing_stiff"]
    assert check("profil", "jump_squat", knee=soft, ankle_y=ankle) == []


def test_hidden_joint_disables_the_rule() -> None:
    mostly_hidden = [None, None, None, None, 125, 125, 135, 150, 170]
    assert check("profil", knee=mostly_hidden) == []


def test_measures_are_in_torso_lengths() -> None:
    points = [Landmark(0.0, 0.0, 0.0, 0.0)] * 33
    for index, (x, y) in {
        11: (480, 100),
        12: (520, 100),
        23: (480, 200),
        24: (520, 200),
        25: (470, 300),
        26: (530, 300),
        27: (450, 400),
        28: (550, 400),
    }.items():
        points[index] = Landmark(x / 1000, y / 1000, 0.0, 1.0)
    measures = FeatureExtractor(0.5).process(PoseFrame(0, tuple(points), 1000, 1000)).measures
    assert measures["hip_y"] == pytest.approx(2.0)
    assert measures["ankle_y"] == pytest.approx(4.0)
    assert measures["knee_ankle_ratio"] == pytest.approx(0.6)
    assert measures["hip_vy"] is None
