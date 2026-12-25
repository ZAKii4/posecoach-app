"""Le2i extraction helpers and final-test scoring, without the dataset."""

from pathlib import Path

from eval.eval_fall_le2i import clip_outcome, evaluate, summarize
from extract.le2i import clip_name, pairs, parse_annotation
from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.fall import FallState as S
from posecoach.recording import write_recording

N, HIT, C = S.NORMAL, S.IMPACT, S.CONFIRMING


def body(t: int, hip: tuple, shoulder: tuple, foot: tuple) -> PoseFrame:
    points = [Landmark(0.0, 0.0, 0.0, 0.0)] * 33
    for indices, (x, y) in (((11, 12), shoulder), ((23, 24), hip), ((27, 28), foot)):
        for side, index in enumerate(indices):
            points[index] = Landmark((x + 20 * side) / 1000, (y + 5 * side) / 1000, 0.0, 1.0)
    return PoseFrame(t, tuple(points), 1000, 1000)


def standing(t: int) -> PoseFrame:
    return body(t, hip=(500, 500), shoulder=(500, 400), foot=(500, 650))


def lying(t: int) -> PoseFrame:
    return body(t, hip=(500, 800), shoulder=(400, 800), foot=(650, 800))


def test_annotation_and_pairs():
    assert parse_annotation("48\n80\n1,0,0,0,0\n") == (48, 80)
    assert parse_annotation("0\r\n0\r\n") == (0, 0)
    assert parse_annotation("bbox only\n") is None
    names = [
        "Home_01/Videos/video (2).avi",
        "Home_01/Annotation_files/video (2).txt",
        "Home_01/Videos/video (10).avi",
    ]
    assert pairs(names) == [(names[0], names[1])]
    assert clip_name("Coffee_room_01.zip", "Videos/video (3).avi") == "coffee_room_01-03"


def timeline(states):
    return [(0.5 * k, s) for k, s in enumerate(states)]


def test_detected_fall_delay_and_no_false_alarm():
    o = clip_outcome(timeline([N, N, N, N, HIT, C, C]), (2.0, 2.5))
    assert o["detected"] and not o["false_alarm"]
    assert o["delay_s"] == 0.0 and o["pre_fall_s"] == 1.0


def test_alarm_long_before_the_fall_is_a_false_alarm_and_misses_it():
    o = clip_outcome(timeline([N, HIT, C, N, N, N, N, N, N, N, N, N]), (5.0, 5.5))
    assert o["false_alarm"] and not o["detected"]


def test_clip_without_fall_counts_its_whole_length():
    o = clip_outcome(timeline([N] * 9), None)
    assert not o["detected"] and not o["false_alarm"] and o["pre_fall_s"] == 4.0


def test_summary():
    outcomes = {
        "a": clip_outcome(timeline([N, N, N, N, HIT, C]), (2.0, 2.5)),
        "b": clip_outcome(timeline([N] * 6), (2.0, 2.5)),
        "c": clip_outcome(timeline([N, C] + [N] * 7199), None),
    }
    s = summarize(outcomes, {"a": True, "b": True, "c": False})
    assert (s["detected"], s["falls"], s["missed"], s["false_alarms"]) == (1, 2, ["b"], 1)
    assert s["sensitivity_ci95"][0] < 0.5 < s["sensitivity_ci95"][1]


def test_end_to_end_on_a_synthetic_recording(tmp_path):
    config = load_thresholds(Path("config/thresholds.json"))
    fps = 30
    frames = [standing(k * 33_333) for k in range(60)]
    frames += [lying(k * 33_333) for k in range(60, 120)]
    context = {
        "subject": "s00",
        "exercise": "fall",
        "view": "unknown",
        "source": "mediapipe",
        "device": "le2i",
        "fps": fps,
        "consent": True,
        "width": frames[0].width,
        "height": frames[0].height,
        "fall_frames": [55, 70],
    }
    write_recording(tmp_path / "home_01-01.csv", frames, context)
    outcomes, falls = evaluate(tmp_path, config)
    assert falls == {"home_01-01": True}
    assert outcomes["home_01-01"]["detected"]


def test_the_config_margins_are_the_defaults_used_by_the_tests():
    config = load_thresholds(Path("config/thresholds.json"))
    from eval.eval_fall_le2i import MARGINS

    assert config["fall_le2i"] == MARGINS
