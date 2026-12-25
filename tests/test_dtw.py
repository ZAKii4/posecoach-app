"""Tests for posecoach.dtw (M7)."""

import numpy as np
import pytest

from posecoach.dtw import dtw, score


def test_identical_sequences_have_zero_distance_and_diagonal_path() -> None:
    result = dtw([1.0, 2.0, 3.0], [1.0, 2.0, 3.0], band=1)
    assert result.distance == 0
    assert result.path == [(0, 0), (1, 1), (2, 2)]


def test_hand_computed_example() -> None:
    # [1, 3, 4] vs [1, 4]: 0 + |3 - 4| + 0 = 1, over a path of 3 pairs.
    result = dtw([1.0, 3.0, 4.0], [1.0, 4.0], band=2)
    assert result.distance == 1.0
    assert result.path == [(0, 0), (1, 1), (2, 1)]
    assert result.normalized == pytest.approx(1 / 3)


def test_same_movement_at_half_speed_is_much_closer_than_euclidean() -> None:
    def movement(n: int) -> np.ndarray:
        return 170 - 80 * np.sin(np.linspace(0, np.pi, n)) ** 2

    slow, fast = movement(60), movement(30)
    stretched_truncation = np.abs(slow[:30] - fast).mean()
    assert dtw(slow, fast, band=30).normalized < stretched_truncation / 10


def test_multidimensional_frames() -> None:
    a = [[0.0, 0.0], [3.0, 4.0]]
    assert dtw([[0.0, 0.0], [0.0, 0.0]], a, band=1).distance == 5.0


def test_band_is_widened_to_the_length_difference() -> None:
    assert np.isfinite(dtw([0.0] * 10, [0.0] * 3, band=0).distance)


def test_empty_sequence_is_refused() -> None:
    with pytest.raises(ValueError, match="empty"):
        dtw([], [1.0], band=1)


def test_score_is_100_when_identical_and_decreases() -> None:
    assert score(0.0, scale=20.0) == 100.0
    assert score(20.0, scale=20.0) == pytest.approx(100 / np.e)
    assert score(5.0, scale=20.0) > score(10.0, scale=20.0)
