"""Jump squat counting: flight makes the repetition."""

from pathlib import Path

from posecoach.core import load_thresholds
from posecoach.features import Features
from posecoach.reps import RepCounter, RepEvent

THRESHOLDS = load_thresholds(Path("config/thresholds.json"))
GROUND, AIR = 4.0, 3.6

STAND = [(170, GROUND)] * 5
PREPARE = [(140, GROUND), (110, GROUND), (90, GROUND), (90, GROUND), (130, GROUND), (170, GROUND)]
FLIGHT = [(175, AIR)] * 3
LANDING = [(150, GROUND), (110, GROUND), (110, GROUND), (140, GROUND)] + [(170, GROUND)] * 4


def count(samples: list) -> tuple[RepCounter, list[RepEvent]]:
    counter, events = RepCounter(THRESHOLDS), []
    for i, (knee, ankle) in enumerate(samples):
        features = Features(i * 100_000, {"knee_l": knee, "knee_r": knee}, {}, {"ankle_y": ankle})
        event = counter.update(features, "jump_squat")
        if event:
            events.append(event)
    return counter, events


def test_each_jump_counts_once_despite_the_landing_bend() -> None:
    counter, events = count(STAND + 3 * (PREPARE + FLIGHT + LANDING))
    assert counter.count == 3
    assert [e.errors for e in events] == [(), (), ()]


def test_a_squat_without_flight_is_not_a_jump() -> None:
    counter, events = count(STAND + PREPARE + [(170, GROUND)] * 30)
    assert counter.count == 0 and events == []


def test_shallow_preparation_is_counted_and_flagged() -> None:
    shallow = [(150, GROUND), (130, GROUND), (130, GROUND), (130, GROUND), (170, GROUND)]
    counter, events = count(STAND + shallow + FLIGHT + LANDING)
    assert counter.count == 1
    assert events[0].errors == ("depth",)


def test_knees_absorbing_after_touchdown_belong_to_the_same_jump() -> None:
    touchdown = [(175, GROUND)] * 2 + [(130, GROUND), (110, GROUND), (140, GROUND)]
    counter, events = count(STAND + PREPARE + FLIGHT + touchdown + [(170, GROUND)] * 8)
    assert counter.count == 1
    assert min(f.angles["knee_l"] for f in events[0].features[len(PREPARE) + 3 :]) == 110


def count_scaled(samples: list[tuple[float, float, float]]) -> RepCounter:
    """Samples (knee, ankle in pixels, longest torso in pixels) as the extractor gives them."""
    counter = RepCounter(THRESHOLDS)
    for i, (knee, ankle, torso) in enumerate(samples):
        measures = {"ankle_y": ankle / torso, "torso_px": torso}
        counter.update(
            Features(i * 100_000, {"knee_l": knee, "knee_r": knee}, {}, measures), "jump_squat"
        )
    return counter


def in_pixels(samples: list, ground: float = 400, torso: float = 100) -> list:
    return [(knee, ground - (GROUND - ankle) * 100, torso) for knee, ankle in samples]


def test_a_longer_torso_seen_in_flight_does_not_move_the_ground() -> None:
    jump = PREPARE + FLIGHT + LANDING
    samples = in_pixels(STAND + PREPARE + FLIGHT[:1])
    samples += in_pixels(FLIGHT[1:] + LANDING + 2 * jump, torso=104)  # +4 %: ground / torso moves
    assert count_scaled(samples).count == 3


def test_a_step_back_between_two_jumps_does_not_freeze_the_counter() -> None:
    jump = PREPARE + FLIGHT + LANDING
    samples = in_pixels(STAND + jump) + in_pixels([(170, GROUND)] * 15 + 2 * jump, ground=370)
    assert count_scaled(samples).count == 3


def test_a_step_back_while_bending_loses_one_jump_at_most() -> None:
    jump = PREPARE + FLIGHT + LANDING
    samples = in_pixels(STAND + PREPARE[:3])
    samples += in_pixels([(170, GROUND)] * 15 + 3 * jump, ground=370)
    assert count_scaled(samples).count == 3
