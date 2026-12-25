"""Tests for posecoach.video."""

import numpy as np
import pytest

from posecoach.video import FpsMeter, downscale, frame_size_bytes, to_gray


@pytest.mark.parametrize(
    ("bgr", "expected"),
    [((255, 0, 0), 29), ((0, 255, 0), 150), ((0, 0, 255), 76), ((255, 255, 255), 255)],
)
def test_to_gray_uses_luminance_weights_in_bgr_order(bgr: tuple, expected: int) -> None:
    image = np.full((2, 2, 3), bgr, dtype=np.uint8)
    assert to_gray(image)[0, 0] == expected


def test_downscale_gives_requested_size() -> None:
    gray = np.zeros((720, 1280), dtype=np.uint8)
    assert downscale(gray, 160, 120).shape == (120, 160)


def test_frame_size_of_720p_color_image() -> None:
    assert frame_size_bytes(1280, 720, 3) == 2_764_800


def test_fps_meter_measures_30_fps() -> None:
    meter = FpsMeter(window=10)
    assert meter.tick(0.0) is None
    fps = [meter.tick(i / 30) for i in range(1, 20)][-1]
    assert fps == pytest.approx(30.0)
