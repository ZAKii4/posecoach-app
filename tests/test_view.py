"""Tests for posecoach.view (V1): profile / front detection from shoulder and hip widths."""

import pytest

from posecoach import core
from posecoach.view import ViewDetector, view_ratio

CONFIG = {
    "visibility_min": 0.5,
    "view": {"profil_max_ratio": 0.25, "face_min_ratio": 0.45, "window": 5, "min_samples": 3},
}
W = H = 1000  # pixels; a point at x pixels is x / 1000


def frame(shoulder_gap: float, hip_gap: float, torso: float = 100.0, t: int = 0, v: float = 1.0):
    """Centered body: shoulders `shoulder_gap` px apart, hips `hip_gap` px apart, torso long."""
    lm = [core.Landmark(0.5, 0.5, 0.0, 0.0) for _ in range(33)]

    def put(index: int, x: float, y: float, vis: float = v) -> None:
        lm[index] = core.Landmark(x / W, y / H, 0.0, vis)

    put(core.LEFT_SHOULDER, 500 - shoulder_gap / 2, 400)
    put(core.RIGHT_SHOULDER, 500 + shoulder_gap / 2, 400)
    put(core.LEFT_HIP, 500 - hip_gap / 2, 400 + torso)
    put(core.RIGHT_HIP, 500 + hip_gap / 2, 400 + torso)
    return core.PoseFrame(t, tuple(lm), W, H)


def test_ratio_worked_example_front():
    # 45 px shoulders and hips over a 100 px torso: r = 0.45
    assert view_ratio(frame(45, 45), 0.5) == pytest.approx(0.45)


def test_ratio_worked_example_profile():
    assert view_ratio(frame(8, 6), 0.5) == pytest.approx(0.07)


def test_invisible_point_gives_none():
    assert view_ratio(frame(45, 45, v=0.1), 0.5) is None


def test_zero_torso_gives_none():
    assert view_ratio(frame(45, 45, torso=0.0), 0.5) is None


def feed(detector: ViewDetector, frames) -> str | None:
    result = None
    for f in frames:
        result = detector.update(f)
    return result


def test_front_profile_and_undetermined():
    assert feed(ViewDetector(CONFIG), [frame(45, 45)] * 5) == "face"
    assert feed(ViewDetector(CONFIG), [frame(8, 6)] * 5) == "profil"
    assert feed(ViewDetector(CONFIG), [frame(30, 30)] * 5) is None  # r = 0.30: in between


def test_needs_min_samples():
    detector = ViewDetector(CONFIG)
    assert detector.update(frame(45, 45)) is None
    assert detector.update(frame(45, 45)) is None
    assert detector.update(frame(45, 45)) == "face"


def test_median_ignores_one_aberrant_frame():
    frames = [frame(45, 45)] * 2 + [frame(0, 0)] + [frame(45, 45)] * 2
    assert feed(ViewDetector(CONFIG), frames) == "face"


def test_frames_without_a_ratio_do_not_count():
    detector = ViewDetector(CONFIG)
    for _ in range(10):
        assert detector.update(frame(45, 45, v=0.1)) is None


def test_reset_forgets():
    detector = ViewDetector(CONFIG)
    feed(detector, [frame(45, 45)] * 5)
    detector.reset()
    assert detector.update(frame(45, 45)) is None
