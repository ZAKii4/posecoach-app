"""A2: pure parts of the cross-validated fall descriptor study."""

import random

from eval.fall_descriptors import choose, cross_validate, ellipse_deg, episode, predict, split


def test_ellipse_of_a_vertical_and_a_horizontal_body():
    assert ellipse_deg([(0, y) for y in range(10)]) < 1
    assert ellipse_deg([(x, 0.1 * (x % 2)) for x in range(10)]) > 89
    assert ellipse_deg([(0, 0), (1, 1)]) is None


def test_episode_peak_and_deceleration():
    t = [0.1 * k for k in range(10)]
    vy = [0, 0.5, 2.0, 3.0, 1.5, 0.0, 0.0, 0.0, 0.0, 0.0]
    state = [0, 0, 1, 1, 2, 2, 2, 2, 2, 2]
    e = episode(t, vy, state)
    assert e["peak_vy"] == 3.0 and e["confirm"] == 4
    assert abs(e["decel"] - (3.0 - 0.0) / 0.3) < 1e-9
    assert episode(t, vy, [0] * 10) is None


def _row(fall, detected, value):
    return {"fall": fall, "detected": detected, "peak_vy": value}


def test_gate_keeps_unmeasurable_alarms_and_never_adds_one():
    assert predict(_row(False, True, None), "peak_vy", 5.0)
    assert not predict(_row(True, False, 9.0), "peak_vy", 0.0)
    assert not predict(_row(False, True, 1.0), "peak_vy", 1.5)


def test_safety_first_threshold_keeps_every_training_fall():
    rows = [
        _row(True, True, 2.0),
        _row(True, True, 1.6),
        _row(False, True, 1.4),
        _row(True, False, 0.2),
    ]
    assert choose(rows, "peak_vy") == 1.6


def test_split_is_stratified_and_complete():
    rows = [_row(k < 6, True, k) for k in range(14)]
    a, b = split(rows, random.Random(1))
    assert sum(r["fall"] for r in a) == 3 and len(a) + len(b) == 14


def test_a_separable_descriptor_removes_false_alarms_under_cross_validation():
    rows = [_row(True, True, 2 + k / 10) for k in range(10)] + [
        _row(False, True, 1 + k / 20) for k in range(10)
    ]
    base, gated = cross_validate(rows, None, 20), cross_validate(rows, "peak_vy", 20)
    assert base["specificity"] == 0
    assert gated["specificity"] == 1 and gated["sensitivity"] > 0.8
