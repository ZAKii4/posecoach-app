"""Tests for the video -> skeleton extraction (no model needed)."""

from types import SimpleNamespace

import numpy as np

from extract.extract_pose import crop_right_half, to_pose_frame


def point(x: float, visibility: float = 0.9) -> SimpleNamespace:
    return SimpleNamespace(x=x, y=0.5, z=-0.1, visibility=visibility)


def test_points_keep_order_and_normalized_coordinates() -> None:
    frame = to_pose_frame([point(i / 100) for i in range(33)], 40_000, 320, 240)
    assert frame is not None
    assert (frame.t, frame.width, frame.height) == (40_000, 320, 240)
    assert frame.landmarks[25].x == 0.25
    assert frame.landmarks[25].v == 0.9


def test_non_finite_pose_is_skipped() -> None:
    points = [point(0.1) for _ in range(32)] + [point(float("nan"))]
    assert to_pose_frame(points, 0, 320, 240) is None


def test_right_half_is_the_colour_image() -> None:
    image = np.zeros((2, 6, 3), dtype=np.uint8)
    image[:, 3:] = 7
    half = crop_right_half(image)
    assert half.shape == (2, 3, 3)
    assert (half == 7).all()
