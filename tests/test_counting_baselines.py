"""A4: classical counting baselines (valleys by prominence, period by autocorrelation)."""

import math

import pytest

from eval.counting_baselines import count_autocorr, count_peaks, period_autocorr, prominences

FPS = 25


def squats(n: int, period_s: float = 2.0, low: float = 85.0, rest_s: float = 1.0) -> list[float]:
    rest = [175.0] * int(rest_s * FPS)
    k = int(period_s * FPS)
    cycle = [175 - (175 - low) * (1 - math.cos(2 * math.pi * i / k)) / 2 for i in range(k)]
    return rest + cycle * n + rest


def times(values: list) -> list[float]:
    return [i / FPS for i in range(len(values))]


def test_prominence_of_a_valley_is_its_depth_below_the_lower_side() -> None:
    # Valley at 90 between sides 170 (left) and 150 (right): prominence 150 - 90 = 60.
    values = [170, 130, 90, 120, 150]
    assert prominences(values) == {2: pytest.approx(60.0)}


def test_peaks_count_full_squats_and_ignore_small_dips() -> None:
    values = squats(5)
    assert count_peaks(values, times(values), prominence_deg=40, min_distance_s=0.5) == 5
    shallow = squats(3, low=150)  # 25 deg dips
    assert count_peaks(shallow, times(shallow), prominence_deg=40, min_distance_s=0.5) == 0


def test_peaks_merge_two_valleys_closer_than_the_minimum_distance() -> None:
    values = [175, 120, 90, 100, 92, 130, 175]  # a wobble at the bottom: one squat
    assert count_peaks(values, times(values), prominence_deg=40, min_distance_s=0.5) == 1


def test_missing_values_are_interpolated_not_invented_as_valleys() -> None:
    values: list[float | None] = list(squats(4))
    for i in range(0, len(values), 7):
        values[i] = None
    assert count_peaks(values, times(values), prominence_deg=40, min_distance_s=0.5) == 4
    assert count_peaks([None] * 10, times([None] * 10), prominence_deg=40, min_distance_s=0.5) == 0


def test_autocorrelation_finds_the_period_and_the_count() -> None:
    values = squats(6, period_s=1.6)
    assert period_autocorr(values, times(values), 0.6, 5.0) == pytest.approx(1.6, abs=1 / FPS)
    assert count_autocorr(values, times(values), 0.6, 5.0, 30) == 6


def test_autocorrelation_gives_zero_without_movement() -> None:
    still = [175.0 + 0.5 * math.sin(i) for i in range(100)]
    assert count_autocorr(still, times(still), 0.6, 5.0, 30) == 0
