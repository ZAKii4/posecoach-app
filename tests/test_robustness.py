"""Bad inputs must give None or an error, never an invented value (audit C4, M1-M3)."""

import json
import math

import numpy as np
import pytest

from posecoach.core import Landmark, PoseFrame
from posecoach.dtw import dtw
from posecoach.features import FeatureExtractor, Features, joint_angle
from posecoach.recording import header, read_recording, write_recording
from posecoach.reps import counting_angle
from posecoach.stabilizer import Kalman1D, MovingAverage, OneEuroFilter, normalize

NAN = float("nan")

CONTEXT = {
    "subject": "s01",
    "exercise": "squat",
    "view": "side",
    "source": "test",
    "device": "test",
    "fps": 30,
    "consent": True,
    "width": 480,
    "height": 640,
}


def pose(t: int, v: float = 1.0, count: int = 33, width: int = 480) -> PoseFrame:
    return PoseFrame(t, (Landmark(0.5, 0.5, 0.0, v),) * count, width, 640)


@pytest.mark.parametrize("bad", [NAN, float("inf")])
def test_non_finite_point_gives_no_angle(bad: float) -> None:
    assert joint_angle((bad, 0), (0, 0), (1, 0)) is None


def test_non_finite_visibility_is_not_visible() -> None:
    landmarks = [Landmark(0.0, 0.0, 0.0, 0.0)] * 33
    landmarks[23] = Landmark(0.5, 0.2, 0.0, 1.0)
    landmarks[25] = Landmark(0.5, 0.4, 0.0, 1.0)
    landmarks[27] = Landmark(0.5, 0.6, 0.0, NAN)
    features = FeatureExtractor(0.5).process(PoseFrame(0, tuple(landmarks), 480, 640))
    assert features.angles["knee_l"] is None


def test_counting_angle_ignores_non_finite_sides() -> None:
    features = Features(0, {"knee_l": NAN, "knee_r": 100.0}, {})
    assert counting_angle(features, "knee") == 100.0


@pytest.mark.parametrize("make", [lambda: Kalman1D(0.01, 0.005), lambda: OneEuroFilter(1, 0.5, 1)])
@pytest.mark.parametrize("measurement,t", [(NAN, 0.1), (None, 0.1), (0.9, 0.0), (0.9, -1.0)])
def test_filter_ignores_bad_samples(make, measurement, t) -> None:
    clean, dirty = make(), make()
    clean.update(0.5, 0.0)
    dirty.update(0.5, 0.0)
    assert dirty.update(measurement, t) is None
    assert dirty.update(0.6, 0.2) == pytest.approx(clean.update(0.6, 0.2), abs=2e-3)


def test_kalman_covariance_stays_positive_after_time_goes_back() -> None:
    kalman = Kalman1D(0.01, 0.005)
    for value, t in [(0.5, 0.0), (0.5, 1.0), (0.5, 0.0)]:
        kalman.update(value, t)
    assert min(np.linalg.eigvalsh(kalman._covariance)) >= 0


@pytest.mark.parametrize("bad", [None, NAN])
def test_dtw_refuses_non_finite_values(bad) -> None:
    with pytest.raises(ValueError, match="finite"):
        dtw([170, bad, 90], [170, 100, 90], band=2)


@pytest.mark.parametrize(
    "frames,context,message",
    [
        ([pose(0), pose(1, count=32)], CONTEXT, "landmarks"),
        ([pose(0), pose(0)], CONTEXT, "increase"),
        ([pose(5), pose(4)], CONTEXT, "increase"),
        ([pose(0), pose(1, width=640)], CONTEXT, "size"),
        ([pose(0), pose(1, v=NAN)], CONTEXT, "non-finite"),
        ([pose(0.0), pose(1.0)], CONTEXT, "integer"),
        ([pose(0), pose(1)], {**CONTEXT, "subject": "Alice"}, "pseudonym"),
        ([pose(0), pose(1)], {**CONTEXT, "subject": "s\u0660\u0661"}, "pseudonym"),
        ([pose(0), pose(1)], {**CONTEXT, "width": 1920}, "context size"),
        ([pose(0), pose(1)], {**CONTEXT, "fps": NAN}, "context"),
        ([pose(0), pose(1)], {**CONTEXT, "device": object()}, "context"),
        ([], CONTEXT, "two frames"),
    ],
)
def test_write_refuses_invalid_recordings(tmp_path, frames, context, message) -> None:
    with pytest.raises(ValueError, match=message):
        write_recording(tmp_path / "a.csv", frames, context)
    assert not list(tmp_path.iterdir())


def _row(t: int, values: int = 132, fill: str = "0.5") -> str:
    return ",".join([str(t)] + [fill] * values)


@pytest.mark.parametrize(
    "rows",
    [
        [_row(0, 128)],
        [_row(0, 136)],
        [_row(0, 131)],
        [_row(0, fill="nan")],
        [_row(10), _row(10)],
    ],
)
def test_read_refuses_malformed_rows(tmp_path, rows) -> None:
    path = tmp_path / "a.csv"
    path.write_text("\n".join([",".join(header()), *rows]), encoding="utf-8")
    path.with_suffix(".json").write_text(json.dumps(CONTEXT), encoding="utf-8")
    with pytest.raises(ValueError, match="line"):
        read_recording(path)


def test_valid_recording_round_trips_with_unix_line_endings(tmp_path) -> None:
    path = tmp_path / "a.csv"
    write_recording(path, [pose(0), pose(33_000)], CONTEXT)
    frames, _ = read_recording(path)
    assert frames == [pose(0), pose(33_000)]
    assert b"\r" not in path.read_bytes()
    assert math.isfinite(frames[0].landmarks[0].x)


@pytest.mark.parametrize("content", ["", "abc", "1.5"])
def test_read_errors_name_the_file(tmp_path, content) -> None:
    path = tmp_path / "a.csv"
    rows = {"": "", "abc": _row(0, fill="abc"), "1.5": _row(1.5)}[content]
    path.write_text(",".join(header()) + "\n" + rows if content else "", encoding="utf-8")
    path.with_suffix(".json").write_text(json.dumps(CONTEXT), encoding="utf-8")
    with pytest.raises(ValueError, match="a.csv"):
        read_recording(path)


@pytest.mark.parametrize("width", [None, 0, -480, 480.5])
def test_read_refuses_bad_image_size(tmp_path, width) -> None:
    path = tmp_path / "a.csv"
    path.write_text("\n".join([",".join(header()), _row(0)]), encoding="utf-8")
    context = {key: value for key, value in CONTEXT.items() if key != "width"}
    if width is not None:
        context["width"] = width
    path.with_suffix(".json").write_text(json.dumps(context), encoding="utf-8")
    with pytest.raises(ValueError, match="width"):
        read_recording(path)


@pytest.mark.parametrize("index", [23, 0])
def test_normalize_refuses_non_finite_coordinates(index) -> None:
    landmarks = [Landmark(0.5, 0.5, 0.0, 1.0)] * 33
    landmarks[11] = landmarks[12] = Landmark(0.5, 0.2, 0.0, 1.0)
    landmarks[index] = Landmark(NAN, 0.5, 0.0, 1.0)
    assert normalize(PoseFrame(0, tuple(landmarks), 480, 640), 0.5) is None


@pytest.mark.parametrize("make", [lambda: Kalman1D(0.01, 0.005), lambda: OneEuroFilter(1, 0.5, 1)])
@pytest.mark.parametrize("bad_t", [NAN, float("inf")])
def test_filter_survives_a_non_finite_time(make, bad_t) -> None:
    filtered = make()
    assert filtered.update(0.5, bad_t) is None
    assert filtered.update(0.5, 0.0) == 0.5
    assert filtered.update(0.5, bad_t) is None
    assert filtered.update(0.5, 0.1) == pytest.approx(0.5)


@pytest.mark.parametrize("bad", [NAN, None])
def test_moving_average_skips_bad_samples(bad) -> None:
    average = MovingAverage(3)
    average.update(1.0)
    assert average.update(bad) is None
    assert average.update(3.0) == 2.0


def test_out_of_order_frame_does_not_become_the_velocity_reference() -> None:
    def leg(t: int, ankle_x: float) -> PoseFrame:
        landmarks = [Landmark(0.0, 0.0, 0.0, 0.0)] * 33
        landmarks[23] = Landmark(0.5, 0.2, 0.0, 1.0)
        landmarks[25] = Landmark(0.5, 0.4, 0.0, 1.0)
        landmarks[27] = Landmark(ankle_x, 0.6, 0.0, 1.0)
        return PoseFrame(t, tuple(landmarks), 480, 640)

    extractor = FeatureExtractor(0.5)
    extractor.process(leg(1_000_000, 0.5))
    extractor.process(leg(500_000, 0.7))
    assert extractor.process(leg(1_100_000, 0.5)).velocities["knee_l"] == pytest.approx(0.0)
