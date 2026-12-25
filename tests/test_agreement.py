"""Agreement between annotators: Cohen's kappa, ICC and the matching of repetitions."""

import pytest

from data.annotations import RepAnnotation
from eval.agreement import cohen_kappa, icc, match_reps

# Shrout and Fleiss (1979), table 2: 6 targets rated by 4 judges.
SHROUT_FLEISS = [
    [9, 2, 5, 8],
    [6, 1, 3, 2],
    [8, 4, 6, 8],
    [7, 1, 2, 6],
    [10, 5, 6, 9],
    [6, 2, 4, 7],
]


def test_kappa_of_the_worked_example() -> None:
    # 8 of 10 reps agree; each annotator says "error" half of the time: kappa = 0.6.
    a = [1, 1, 1, 1, 1, 0, 0, 0, 0, 0]
    b = [1, 1, 1, 1, 0, 1, 0, 0, 0, 0]
    assert cohen_kappa(a, b) == pytest.approx(0.6)


def test_kappa_extremes() -> None:
    assert cohen_kappa([1, 0, 1, 0], [1, 0, 1, 0]) == pytest.approx(1.0)
    assert cohen_kappa([1, 0, 1, 0], [0, 1, 0, 1]) == pytest.approx(-1.0)


def test_kappa_is_undefined_without_variation() -> None:
    assert cohen_kappa([1, 1, 1], [1, 1, 1]) is None


def test_icc_matches_the_published_values() -> None:
    assert icc(SHROUT_FLEISS, kind="2,1") == pytest.approx(0.29, abs=0.005)
    assert icc(SHROUT_FLEISS, kind="3,1") == pytest.approx(0.71, abs=0.005)


def rep(index: int, start: int, end: int) -> RepAnnotation:
    return RepAnnotation("r", index, start, end, (), (None, None))


def test_repetitions_are_matched_by_overlap() -> None:
    a = [rep(1, 0, 100), rep(2, 120, 220), rep(3, 240, 340)]
    b = [rep(1, 10, 110), rep(2, 250, 350)]  # b missed the second one
    pairs = match_reps(a, b, min_iou=0.5)
    assert [(x.rep_index, y.rep_index) for x, y in pairs] == [(1, 1), (3, 2)]
