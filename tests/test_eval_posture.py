"""Posture evaluation: precision and recall of each error code against the scripted fault."""

import pytest

from eval.eval_posture import score_codes


def test_precision_and_recall_of_a_worked_example() -> None:
    # Each item: (scripted fault of the series, codes detected on one repetition).
    reps = [
        ("depth", {"depth"}),  # true positive
        ("depth", set()),  # missed: false negative
        ("depth", {"depth", "trunk"}),  # depth found, trunk is extra: trunk false positive
        (None, {"depth"}),  # correct squat flagged: false positive
        (None, set()),  # correct, nothing flagged
    ]
    scores = score_codes(reps, codes=("depth", "trunk"))
    assert scores["depth"]["tp"] == 2
    assert scores["depth"]["fp"] == 1
    assert scores["depth"]["fn"] == 1
    assert scores["depth"]["precision"] == pytest.approx(2 / 3)
    assert scores["depth"]["recall"] == pytest.approx(2 / 3)
    assert scores["trunk"]["fp"] == 1
    assert scores["trunk"]["recall"] is None  # no repetition had a scripted trunk fault


def test_no_detection_gives_no_precision() -> None:
    scores = score_codes([("depth", set())], codes=("depth",))
    assert scores["depth"]["precision"] is None
    assert scores["depth"]["recall"] == 0.0
