"""Tests for posecoach.quality (M0)."""

from pathlib import Path

import cv2
import numpy as np
import pytest

from posecoach.core import Landmark, load_thresholds
from posecoach.quality import JOINTS, brightness, framing, framing_ok, sharpness, subject_ratio


def checkerboard() -> np.ndarray:
    rows, cols = np.indices((120, 160))
    return (((rows // 8 + cols // 8) % 2) * 255).astype(np.uint8)


def body(x: float = 0.5, y: float = 0.5, v: float = 1.0) -> list[Landmark]:
    return [Landmark(x, y, 0.0, v) for _ in range(33)]


def test_black_image_has_zero_brightness_and_sharpness() -> None:
    black = np.zeros((120, 160), dtype=np.uint8)
    assert brightness(black) == 0
    assert sharpness(black) == 0


def test_blur_lowers_sharpness() -> None:
    sharp = checkerboard()
    assert sharpness(cv2.GaussianBlur(sharp, (9, 9), 0)) < sharpness(sharp)


def test_framing_ok_when_body_is_inside() -> None:
    assert framing_ok(body(), visibility_min=0.5, margin=0.02)


def test_framing_fails_when_an_ankle_is_outside() -> None:
    landmarks = body()
    landmarks[27] = Landmark(0.5, 1.05, 0.0, 1.0)
    assert not framing_ok(landmarks, visibility_min=0.5, margin=0.02)


def test_framing_fails_when_a_knee_is_invisible() -> None:
    landmarks = body()
    landmarks[25] = Landmark(0.5, 0.5, 0.0, 0.2)
    assert not framing_ok(landmarks, visibility_min=0.5, margin=0.02)


def test_to_gray_matches_the_integer_formula_on_known_colours():
    from posecoach.quality import to_gray

    pixels = np.array([[[0, 0, 0], [255, 255, 255], [0, 0, 255], [255, 0, 0]]], dtype=np.uint8)
    gray = to_gray(pixels)[0].tolist()
    # Y = (3735 B + 19235 G + 9798 R + 16384) >> 15
    assert gray == [0, 255, (255 * 9798 + 16384) >> 15, (255 * 3735 + 16384) >> 15]


def _body(points: dict[int, tuple[float, float]]) -> list:
    return [
        Landmark(*points[i], 0.0, 0.9) if i in points else Landmark(0.0, 0.0, 0.0, 0.0)
        for i in range(33)
    ]


def test_subject_ratio_sees_a_dark_person_against_a_bright_window() -> None:
    gray = np.full((10, 10), 200, dtype=np.uint8)
    gray[2:8, 3:6] = 50  # the person, much darker than the scene
    body = _body({11: (0.3, 0.2), 28: (0.6, 0.8)})  # box x 3..6, y 2..8
    assert subject_ratio(gray, body, 0.5) == pytest.approx(50 / 200)


def test_subject_ratio_is_none_without_a_person_or_an_outside() -> None:
    gray = np.full((4, 4), 100, dtype=np.uint8)
    assert subject_ratio(gray, _body({}), 0.5) is None
    assert subject_ratio(gray, _body({0: (0.0, 0.0), 1: (1.0, 1.0)}), 0.5) is None
    assert (
        subject_ratio(np.zeros((4, 4), np.uint8), _body({0: (0.5, 0.5), 1: (0.75, 0.75)}), 0.5)
        is None
    )


CONFIG = load_thresholds(Path("config/thresholds.json"))


def _changed(**points: Landmark) -> list[Landmark]:
    """The whole body inside the image, except e.g. ankle_r=Landmark(...)."""
    landmarks = body(v=0.9)
    for key, value in points.items():
        name, side = key.split("_")
        landmarks[JOINTS[name] + (side == "r")] = value
    return landmarks


HIDDEN, BELOW, LEFT = (
    Landmark(0.5, 0.5, 0.0, 0.1),
    Landmark(0.5, 1.1, 0.0, 0.9),
    Landmark(0.0, 0.5, 0.0, 0.9),
)


def test_a_pure_profile_with_a_hidden_far_side_is_well_framed() -> None:
    far = _changed(shoulder_r=HIDDEN, hip_r=HIDDEN, knee_r=HIDDEN, ankle_r=HIDDEN)
    assert framing(far, "squat", "profil", CONFIG).ok
    # The general rule refused it (M10), and a front view still needs both sides.
    assert not framing_ok(far, 0.5, 0.02)
    assert framing(far, "squat", "face", CONFIG).missing == ("shoulder", "hip", "knee", "ankle")


def test_dips_need_the_arms_but_not_the_feet() -> None:
    feet_out = _changed(ankle_l=BELOW, ankle_r=BELOW, knee_l=BELOW, knee_r=BELOW)
    assert framing(feet_out, "dips", "profil", CONFIG).ok
    no_arms = _changed(wrist_l=HIDDEN, wrist_r=HIDDEN, elbow_l=HIDDEN, elbow_r=HIDDEN)
    assert framing(no_arms, "dips", "profil", CONFIG).missing == ("elbow", "wrist")
    assert framing(no_arms, "squat", "profil", CONFIG).ok


def test_one_side_must_be_complete_not_half_of_each() -> None:
    mixed = _changed(ankle_l=HIDDEN, shoulder_r=HIDDEN)
    assert framing(mixed, "squat", "profil", CONFIG).missing == ("ankle",)


def test_off_centre_only_when_everything_missing_is_beyond_a_side_margin() -> None:
    assert framing(_changed(knee_l=LEFT, knee_r=LEFT), "squat", "profil", CONFIG).off_centre
    assert not framing(_changed(ankle_l=BELOW, ankle_r=BELOW), "squat", "face", CONFIG).off_centre
    assert not framing(body(v=0.9), "squat", "face", CONFIG).off_centre


def test_an_exercise_without_a_framing_rule_gives_none() -> None:
    assert framing(body(), "rest", "profil", CONFIG) is None
