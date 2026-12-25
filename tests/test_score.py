"""A5: transparent composite score of a repetition (0-100) from readable sub-scores."""

from pathlib import Path

import pytest

from posecoach.core import load_thresholds
from posecoach.score import rep_score

CONFIG = load_thresholds(Path(__file__).parents[1] / "config/thresholds.json")


def score(**kw):
    args = {
        "exercise": "squat",
        "min_angle": 100.0,
        "errors": 0,
        "descent_s": 1.0,
        "regularity": 100.0,
        "knee_diff": 0.0,
        "view": "face",
    }
    return rep_score(CONFIG, **{**args, **kw})


def test_a_perfect_repetition_scores_100_everywhere() -> None:
    s = score()
    assert (s.amplitude, s.posture, s.control, s.regularity, s.symmetry) == (
        100,
        100,
        100,
        100,
        100,
    )
    assert s.total == pytest.approx(100)


def test_amplitude_is_linear_between_the_top_and_the_bottom_thresholds() -> None:
    # squat: angle_up 160, angle_down 100. Stopping at 130 is halfway: 50.
    assert score(min_angle=130.0).amplitude == pytest.approx(50)
    assert score(min_angle=60.0).amplitude == 100  # deeper than needed is not penalized
    assert score(min_angle=170.0).amplitude == 0


def test_each_error_costs_the_configured_penalty() -> None:
    assert score(errors=1).posture == pytest.approx(50)
    assert score(errors=3).posture == 0


def test_control_rewards_a_slow_descent_up_to_the_target() -> None:
    assert score(descent_s=0.5).control == pytest.approx(50)
    assert score(descent_s=2.0).control == 100


def test_symmetry_is_only_scored_in_front_view() -> None:
    assert score(knee_diff=10.0).symmetry == pytest.approx(50)  # scale 20 deg
    assert score(view="profil").symmetry is None


def test_missing_parts_are_left_out_and_the_weights_renormalized() -> None:
    s = score(regularity=None, view="profil", min_angle=130.0)
    # weights 0.3 amplitude, 0.3 posture, 0.15 control: (0.3*50 + 0.3*100 + 0.15*100) / 0.75
    assert s.total == pytest.approx((0.3 * 50 + 0.3 * 100 + 0.15 * 100) / 0.75)
    nothing = score(min_angle=None, descent_s=None, regularity=None, view="profil", errors=None)
    assert nothing.total is None
