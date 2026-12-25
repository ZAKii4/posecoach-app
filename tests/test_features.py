"""Tests for posecoach.features (M4)."""

import pytest

from posecoach.core import Landmark, PoseFrame
from posecoach.features import FeatureExtractor, joint_angle, trunk_angle


@pytest.mark.parametrize(
    ("c", "expected"), [((1, 0), 90.0), ((0, -1), 180.0), ((0, 1), 0.0), ((1, 1), 45.0)]
)
def test_joint_angle_on_known_triangles(c: tuple, expected: float) -> None:
    assert joint_angle((0, 1), (0, 0), c) == pytest.approx(expected)


def test_joint_angle_of_overlapping_points_is_none() -> None:
    assert joint_angle((0, 0), (0, 0), (1, 0)) is None


def test_trunk_angle_from_vertical() -> None:
    assert trunk_angle(hip=(0, 100), shoulder=(0, 0)) == pytest.approx(0.0)
    assert trunk_angle(hip=(0, 100), shoulder=(100, 0)) == pytest.approx(45.0)


def frame(t: int, ankle: tuple, v: float = 1.0) -> PoseFrame:
    """Left leg in a 1000 x 2000 image: hip above the knee, ankle given in pixels."""
    landmarks = [Landmark(0.0, 0.0, 0.0, 0.0)] * 33
    landmarks[23] = Landmark(0.5, 0.25, 0.0, 1.0)
    landmarks[25] = Landmark(0.5, 0.35, 0.0, 1.0)
    landmarks[27] = Landmark(ankle[0] / 1000, ankle[1] / 2000, 0.0, v)
    return PoseFrame(t, tuple(landmarks), 1000, 2000)


def test_angle_is_computed_in_pixels() -> None:
    # In pixels: knee (500, 700), ankle (600, 800): 135 degrees despite the 1:2 image.
    features = FeatureExtractor(visibility_min=0.5).process(frame(0, (600, 800)))
    assert features.angles["knee_l"] == pytest.approx(135.0)
    assert features.angles["knee_r"] is None


def test_velocity_is_a_finite_difference_in_degrees_per_second() -> None:
    extractor = FeatureExtractor(visibility_min=0.5)
    assert extractor.process(frame(0, (500, 900))).velocities["knee_l"] is None
    features = extractor.process(frame(500_000, (700, 700)))
    assert features.velocities["knee_l"] == pytest.approx(-180.0)


def test_invisible_joint_gives_no_angle_and_no_velocity() -> None:
    extractor = FeatureExtractor(visibility_min=0.5)
    extractor.process(frame(0, (500, 900)))
    features = extractor.process(frame(33_000, (500, 900), v=0.2))
    assert features.angles["knee_l"] is None
    assert features.velocities["knee_l"] is None


def test_horizontal_positions_are_in_torso_lengths_like_the_vertical_ones() -> None:
    # 1000 x 2000 image; left shoulder (400, 200), left hip (400, 600): torso 400 px.
    landmarks = [Landmark(0.0, 0.0, 0.0, 0.0)] * 33
    landmarks[11] = Landmark(0.4, 0.1, 0.0, 1.0)
    landmarks[23] = Landmark(0.4, 0.3, 0.0, 1.0)
    landmarks[27] = Landmark(0.6, 0.5, 0.0, 1.0)
    landmarks[28] = Landmark(0.8, 0.5, 0.0, 1.0)
    measures = FeatureExtractor(0.5).process(PoseFrame(0, tuple(landmarks), 1000, 2000)).measures
    assert measures["shoulder_x"] == pytest.approx(400 / 400)
    assert measures["hip_x"] == pytest.approx(400 / 400)
    assert measures["ankle_x"] == pytest.approx(700 / 400)  # mean of the two ankles
    assert measures["ankle_y"] == pytest.approx(1000 / 400)


def test_hidden_ankles_give_no_horizontal_ankle_position() -> None:
    landmarks = [Landmark(0.0, 0.0, 0.0, 0.0)] * 33
    landmarks[11] = Landmark(0.4, 0.1, 0.0, 1.0)
    landmarks[23] = Landmark(0.4, 0.3, 0.0, 1.0)
    measures = FeatureExtractor(0.5).process(PoseFrame(0, tuple(landmarks), 1000, 2000)).measures
    assert measures["ankle_x"] is None and measures["hip_x"] == pytest.approx(1.0)


def test_shin_angle_is_the_tilt_of_the_ankle_to_knee_segment_from_vertical() -> None:
    # Knee (500, 700), ankle (600, 800) in pixels: the shin leans 45 degrees.
    features = FeatureExtractor(visibility_min=0.5).process(frame(0, (600, 800)))
    assert features.angles["shin_l"] == pytest.approx(45.0)
    assert features.angles["shin_r"] is None
    upright = FeatureExtractor(visibility_min=0.5).process(frame(0, (500, 900)))
    assert upright.angles["shin_l"] == pytest.approx(0.0)


def test_wrist_distance_to_the_shoulders_is_in_torso_lengths() -> None:
    # Shoulder (400, 200), hip (400, 600): torso 400 px; wrists at 100 px and 300 px.
    landmarks = [Landmark(0.0, 0.0, 0.0, 0.0)] * 33
    landmarks[11] = Landmark(0.4, 0.1, 0.0, 1.0)
    landmarks[23] = Landmark(0.4, 0.3, 0.0, 1.0)
    landmarks[15] = Landmark(0.5, 0.1, 0.0, 1.0)
    landmarks[16] = Landmark(0.4, 0.25, 0.0, 1.0)
    measures = FeatureExtractor(0.5).process(PoseFrame(0, tuple(landmarks), 1000, 2000)).measures
    assert measures["wrist_shoulder"] == pytest.approx((100 / 400 + 300 / 400) / 2)
    landmarks[15] = landmarks[16] = Landmark(0.0, 0.0, 0.0, 0.0)
    hidden = FeatureExtractor(0.5).process(PoseFrame(0, tuple(landmarks), 1000, 2000)).measures
    assert hidden["wrist_shoulder"] is None
