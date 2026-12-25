"""D2: 3D knee angle from a single image by foreshortening (Taylor 2000)."""

import math

import pytest

from posecoach.depth import angle_3d, bone_length, lift, taylor_angle


def project(p: tuple[float, float, float], yaw_deg: float, scale: float = 400.0):
    """Orthographic camera turned by `yaw_deg` from the profile (x lateral, y up, z forward)."""
    y = math.radians(yaw_deg)
    return (scale * (math.cos(y) * p[2] + math.sin(y) * p[0]), -scale * p[1])


HIP, KNEE, ANKLE = (0.1, 0.55, -0.15), (0.1, 0.35, 0.22), (0.1, 0.0, 0.0)  # deep squat leg


def test_angle_3d_right_angle_and_degenerate() -> None:
    assert angle_3d((1, 0, 0), (0, 0, 0), (0, 0, 1)) == pytest.approx(90)
    assert angle_3d((0, 0, 0), (0, 0, 0), (0, 0, 1)) is None


@pytest.mark.parametrize("yaw", [0, 20, 40, 60])
def test_taylor_recovers_the_true_angle_under_orthographic_projection(yaw: float) -> None:
    truth = angle_3d(HIP, KNEE, ANKLE)
    thigh = 400 * math.dist(HIP, KNEE)
    shin = 400 * math.dist(KNEE, ANKLE)
    a, b, c = (project(p, yaw) for p in (HIP, KNEE, ANKLE))
    assert taylor_angle(a, b, c, thigh, shin) == pytest.approx(truth, abs=1e-6)


def test_the_image_angle_is_wrong_once_the_camera_turns() -> None:
    truth = angle_3d(HIP, KNEE, ANKLE)
    a, b, c = (project(p, 45) for p in (HIP, KNEE, ANKLE))
    image = angle_3d((*a, 0.0), (*b, 0.0), (*c, 0.0))
    assert image is not None and truth is not None
    assert image - truth > 10  # a turned camera makes the squat look shallower


def test_noise_longer_than_the_bone_gives_no_depth() -> None:
    assert lift(30.0, 40.0, 49.0) == 0.0
    assert lift(-30.0, 0.0, 50.0) == pytest.approx(-40.0)
    assert bone_length([]) is None
    assert bone_length([10.0, 12.0, 11.0]) == 11.0
