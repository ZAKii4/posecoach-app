"""Counting metrics and the bootstrap by person (cahier F3: MAE < 0.10, OBO > 80 %)."""

import pytest

from eval.metrics import bootstrap_by_person, normalized_mae, off_by_one


def test_normalized_mae_of_a_worked_example() -> None:
    # (pred, true): errors 1/8, 0/10, 2/5 -> mean of 0.125, 0, 0.4 = 0.175
    assert normalized_mae([(7, 8), (10, 10), (7, 5)]) == pytest.approx(0.175)


def test_off_by_one_counts_the_series_within_one_rep() -> None:
    assert off_by_one([(7, 8), (10, 10), (7, 5), (9, 8)]) == pytest.approx(0.75)


def test_a_series_without_a_true_count_is_refused() -> None:
    with pytest.raises(ValueError, match="true count"):
        normalized_mae([(3, 0)])


def test_bootstrap_resamples_people_not_series() -> None:
    # Person a is perfect, person b always off by 100 %: any resample is a mix of the two,
    # so the interval must cover both extremes and never go outside [0, 1].
    by_person = {"a": [(8, 8), (8, 8)], "b": [(0, 8), (16, 8)]}
    low, high = bootstrap_by_person(by_person, normalized_mae, n=500, seed=1)
    assert (low, high) == (0.0, 1.0)


def test_bootstrap_is_reproducible() -> None:
    by_person = {"a": [(8, 8)], "b": [(7, 8)], "c": [(9, 8)], "d": [(8, 8)]}
    assert bootstrap_by_person(by_person, normalized_mae, seed=3) == bootstrap_by_person(
        by_person, normalized_mae, seed=3
    )
