"""Tests for posecoach.reps (M5)."""

import math
from pathlib import Path

import pytest

from posecoach.core import load_thresholds
from posecoach.features import Features
from posecoach.reps import RepCounter, RepState

# Fixed values, so that tuning config/thresholds.json does not break the logic tests.
CONFIG = {
    "reps": {
        "hysteresis_margin": 10,
        "min_rep_s": 0.4,
        "max_gap_s": 1.0,
        "partial_extension_ratio": 0.7,
        "top_hold_s": 1.5,
        # 1 = no median: the logic tests then read one decision per sample.
        "median_window": 1,
        "landing_s": 0.5,
    },
    "squat": {"angle_up": 160, "angle_down": 100},
    "dips": {"angle_up": 160, "angle_down": 95},
}
STEP = 200_000  # microseconds between two samples


def features(t: int, angle, joint: str = "knee", right="same") -> Features:
    other = angle if right == "same" else right
    return Features(t, {f"{joint}_l": angle, f"{joint}_r": other}, {})


def run(angles: list, exercise: str = "squat", joint: str = "knee", step: int = STEP) -> list:
    counter = RepCounter(CONFIG)
    events = [counter.update(features(i * step, a, joint), exercise) for i, a in enumerate(angles)]
    return [event for event in events if event]


def summary(events: list) -> list:
    return [(e.counted, e.errors) for e in events]


def test_full_squat_is_counted_once() -> None:
    (event,) = run([175, 140, 110, 90, 110, 140, 165])
    assert (event.index, event.counted, event.errors) == (1, True, ())
    assert (event.start_t, event.end_t) == (STEP, 6 * STEP)
    assert len(event.features) == 6


def test_states_follow_the_cycle() -> None:
    counter = RepCounter(CONFIG)
    states = []
    for i, angle in enumerate([175, 140, 100, 109, 111, 160]):
        counter.update(features(i * STEP, angle), "squat")
        states.append(counter.state)
    up, down, bottom, rising = list(RepState)[:4]  # AIRBORNE: jump squat only
    assert states == [up, down, bottom, bottom, rising, up]


def test_jitter_around_the_bottom_threshold_counts_once() -> None:
    assert summary(run([175, 130, 99, 101, 99, 101, 99, 140, 165])) == [(True, ())]


def test_jitter_around_the_top_threshold_counts_nothing() -> None:
    assert run([175, 159, 161, 159, 161]) == []


def test_shallow_squat_is_not_counted_and_flags_depth() -> None:
    assert summary(run([175, 140, 120, 140, 165])) == [(False, ("depth",))]


def test_shallow_dip_flags_rom_bottom() -> None:
    events = run([170, 140, 120, 140, 165], "dips", "elbow")
    assert summary(events) == [(False, ("rom_bottom",))]


def test_dips_use_the_elbow() -> None:
    assert summary(run([170, 130, 90, 130, 165], "dips", "elbow")) == [(True, ())]


def test_index_counts_only_valid_reps() -> None:
    events = run([175, 130, 90, 165, 130, 120, 165, 130, 90, 165])
    assert [(e.index, e.counted) for e in events] == [(1, True), (1, False), (2, True)]


def test_a_set_that_starts_bent_waits_for_the_top_position() -> None:
    assert run([90, 120, 165]) == []
    assert summary(run([90, 165, 130, 90, 165])) == [(True, ())]


def test_a_single_aberrant_frame_is_not_a_rep() -> None:
    assert run([175, 175, 90, 175, 175], step=33_000) == []


def test_short_gap_keeps_the_attempt() -> None:
    assert summary(run([175, 140, 90, None, None, 140, 165])) == [(True, ())]


def test_long_invisibility_drops_the_attempt() -> None:
    assert run([175, 140, 90] + [None] * 10 + [140, 165]) == []


def test_a_hole_in_the_timestamps_drops_the_attempt() -> None:
    counter = RepCounter(CONFIG)
    for t, angle in [(0, 175), (STEP, 90), (600_000_000, 175)]:
        assert counter.update(features(t, angle), "squat") is None


def test_changing_exercise_drops_the_attempt_and_keeps_the_count() -> None:
    counter = RepCounter(CONFIG)
    for i, angle in enumerate([175, 130, 90, 175, 90]):
        counter.update(features(i * STEP, angle), "squat")
    assert counter.update(features(5 * STEP, 170, "elbow"), "dips") is None
    assert (counter.count, counter.state) == (1, RepState.UP)


def test_incomplete_extension_separates_reps_and_flags_rom_top() -> None:
    events = run([170, 130, 90, 130, 155, 90, 130, 155, 90, 130, 165], "dips", "elbow")
    assert summary(events) == [(True, ("rom_top",)), (True, ("rom_top",)), (True, ())]
    assert [e.index for e in events] == [1, 2, 3]
    assert events[0].end_t == events[1].start_t


def test_a_bounce_at_the_bottom_is_one_rep() -> None:
    assert summary(run([175, 90, 135, 90, 165])) == [(True, ())]


def test_sides_are_averaged_and_one_side_is_enough() -> None:
    for pairs in (
        [(175, 175), (130, 130), (80, 120), (165, 165)],
        [(175, None), (130, None), (90, None), (165, None)],
    ):
        counter = RepCounter(CONFIG)
        events = [
            counter.update(features(i * STEP, left, right=right), "squat")
            for i, (left, right) in enumerate(pairs)
        ]
        assert events[-1].counted


def test_unknown_exercise_is_refused() -> None:
    with pytest.raises(NotImplementedError):
        run([175], "rest")


def test_project_thresholds_define_every_counting_key() -> None:
    config = load_thresholds(Path(__file__).resolve().parents[1] / "config" / "thresholds.json")
    assert set(CONFIG["reps"]) <= set(config["reps"])


def test_squat_never_flags_rom_top() -> None:
    events = run([175, 130, 90, 130, 155, 90, 130, 165])
    assert summary(events) == [(True, ()), (True, ())]


def test_dips_without_full_lockout_are_still_counted() -> None:
    events = run([155] + [130, 90, 130, 155] * 3, "dips", "elbow")
    assert summary(events) == [(True, ("rom_top",))] * 2  # the third is closed by the hold


def test_last_rep_without_lockout_is_closed_after_a_hold() -> None:
    events = run([170, 130, 90, 130] + [155] * 12, "dips", "elbow")
    assert summary(events) == [(True, ("rom_top",))]
    assert len(events[0].features) < 14


def test_shallow_attempt_before_a_rep_is_reported_on_its_own() -> None:
    events = run([175, 130, 120] + [155] * 10 + [130, 90, 130, 165])
    assert summary(events) == [(False, ("depth",)), (True, ())]


def test_wobble_near_the_top_is_not_an_attempt() -> None:
    assert run([175, 149] + [152] * 12) == []


def squats(depth: float, outliers: dict[int, float], count: int = 3) -> int:
    """Count cosine-shaped squats at 30 fps from 175 degrees down to `depth`."""
    config = {**CONFIG, "reps": {**CONFIG["reps"], "median_window": 3}}
    counter = RepCounter(config)
    period = 60
    signal = [
        depth + (175 - depth) * (1 + math.cos(2 * math.pi * i / period)) / 2
        for i in range(count * period + 10)
    ]
    for i, angle in outliers.items():
        signal[i] = angle
    for i, angle in enumerate(signal):
        counter.update(features(i * 33_333, angle), "squat")
    return counter.count


@pytest.mark.parametrize(
    ("depth", "outliers", "expected"),
    [
        (85, {}, 3),
        (85, {30: 175.0}, 3),  # standing value in the middle of the bottom
        (120, {30: 90.0}, 0),  # deep value in the middle of a shallow squat
        (158, {30: 90.0}, 0),  # deep value while almost standing
    ],
)
def test_one_aberrant_frame_does_not_change_the_count(depth, outliers, expected) -> None:
    assert squats(depth, outliers) == expected


@pytest.mark.parametrize("window", [0, 2, 1.5])
def test_median_window_must_be_a_positive_odd_integer(window) -> None:
    with pytest.raises(ValueError, match="median_window"):
        RepCounter({**CONFIG, "reps": {**CONFIG["reps"], "median_window": window}})
