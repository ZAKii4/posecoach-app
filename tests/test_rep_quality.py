"""Tests for posecoach.rep_quality (V3): regularity score of a repetition by DTW."""

import math

import pytest

from posecoach.features import Features
from posecoach.rep_quality import RepQualityMonitor, curve, resample
from posecoach.reps import RepEvent

CONFIG = {
    "rep_quality": {"points": 40, "band_ratio": 0.2, "scale_deg": 15, "min_reference": 2},
}


def rep(depth: float = 90.0, samples: int = 30, counted: bool = True, joint: str = "knee"):
    """A squat-like knee curve: 170 -> depth -> 170 (half a cosine each way)."""
    feats = []
    for k in range(samples):
        phase = math.sin(math.pi * k / (samples - 1))  # 0 -> 1 -> 0
        angle = 170 - (170 - depth) * phase
        feats.append(Features(k * 40_000, {f"{joint}_l": angle, f"{joint}_r": angle}, {}))
    return RepEvent(1, 0, samples * 40_000, counted, (), tuple(feats))


def test_resample_keeps_the_ends_and_the_length():
    out = resample([0.0, 10.0, 20.0], 5)
    assert out == pytest.approx([0.0, 5.0, 10.0, 15.0, 20.0])


def test_resample_of_a_single_value_repeats_it():
    assert resample([7.0], 3) == [7.0, 7.0, 7.0]


def test_curve_uses_the_counting_joint_and_skips_hidden_frames():
    event = rep()
    assert len(curve(event, "squat")) == 30
    assert curve(event, "dips") == []  # no elbow in this event


def test_first_reps_have_no_score_then_identical_reps_score_100():
    monitor = RepQualityMonitor(CONFIG)
    assert monitor.update(rep(), "squat") is None
    assert monitor.update(rep(), "squat") is None  # min_reference = 2 earlier reps
    result = monitor.update(rep(), "squat")
    assert result is not None and result.score == pytest.approx(100.0)


def test_a_shallow_rep_scores_lower_than_a_regular_one():
    monitor = RepQualityMonitor(CONFIG)
    for _ in range(3):
        monitor.update(rep(90), "squat")
    regular = monitor.update(rep(90), "squat").score
    monitor2 = RepQualityMonitor(CONFIG)
    for _ in range(3):
        monitor2.update(rep(90), "squat")
    shallow = monitor2.update(rep(130), "squat").score
    assert shallow < regular


def test_a_bigger_gap_gives_a_lower_score():
    scores = []
    for depth in (90, 110, 130):
        monitor = RepQualityMonitor(CONFIG)
        for _ in range(3):
            monitor.update(rep(90), "squat")
        scores.append(monitor.update(rep(depth), "squat").score)
    assert scores[0] > scores[1] > scores[2]


def test_the_medoid_resists_one_aberrant_earlier_rep():
    monitor = RepQualityMonitor(CONFIG)
    monitor.update(rep(90), "squat")
    monitor.update(rep(140), "squat")  # aberrant
    monitor.update(rep(90), "squat")
    result = monitor.update(rep(90), "squat")
    assert result.score == pytest.approx(100.0)


def test_uncounted_attempt_is_ignored_and_reset_forgets():
    monitor = RepQualityMonitor(CONFIG)
    assert monitor.update(rep(counted=False), "squat") is None
    for _ in range(3):
        monitor.update(rep(), "squat")
    monitor.reset()
    assert monitor.update(rep(), "squat") is None
