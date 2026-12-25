"""Side view: one side of the torso is hidden (audit, M9)."""

import pytest

from posecoach.core import torso_points

PIXELS = {11: (130.0, 100.0), 12: (190.0, 100.0), 23: (100.0, 200.0), 24: (160.0, 200.0)}


def test_both_sides_give_the_midpoints() -> None:
    assert torso_points(PIXELS.get) == ((130.0, 200.0), (160.0, 100.0))


@pytest.mark.parametrize("hidden", [(11,), (23,), (11, 23)])
def test_hidden_left_side_falls_back_to_the_right(hidden: tuple) -> None:
    visible = {i: p for i, p in PIXELS.items() if i not in hidden}
    assert torso_points(visible.get) == (PIXELS[24], PIXELS[12])


def test_left_and_right_are_never_mixed() -> None:
    assert torso_points({11: PIXELS[11], 24: PIXELS[24]}.get) is None
