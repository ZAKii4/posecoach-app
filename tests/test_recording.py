"""Tests for posecoach.recording (design document, section 3.2)."""

from pathlib import Path

import pytest

from posecoach.core import Landmark, PoseFrame
from posecoach.recording import header, read_recording, write_recording

CONTEXT = {
    "subject": "s02",
    "exercise": "dips",
    "view": "profil",
    "source": "mlkit",
    "device": "iPhone",
    "fps": 30,
    "consent": True,
}


def frame(t: int) -> PoseFrame:
    landmarks = tuple(Landmark(i / 100, i / 200, -0.1, 0.9) for i in range(33))
    return PoseFrame(t, landmarks, 720, 1280)


def test_header_has_133_columns() -> None:
    columns = header()
    assert len(columns) == 133
    assert columns[:5] == ["t", "x0", "y0", "z0", "v0"]
    assert columns[-1] == "v32"


def test_round_trip(tmp_path: Path) -> None:
    path = tmp_path / "rec.csv"
    context = CONTEXT | {"width": 720, "height": 1280}
    write_recording(path, [frame(0), frame(33_333)], context)
    frames, loaded = read_recording(path)
    assert frames == [frame(0), frame(33_333)]
    assert loaded == context


def test_recording_without_consent_is_refused(tmp_path: Path) -> None:
    context = CONTEXT | {"width": 720, "height": 1280, "consent": False}
    with pytest.raises(ValueError, match="consent"):
        write_recording(tmp_path / "rec.csv", [frame(0)], context)


def test_missing_image_size_is_refused(tmp_path: Path) -> None:
    with pytest.raises(ValueError, match="width"):
        write_recording(tmp_path / "rec.csv", [frame(0)], CONTEXT)


def test_wrong_columns_are_refused(tmp_path: Path) -> None:
    path = tmp_path / "rec.csv"
    path.write_text("t,x0\n0,0.1\n", encoding="utf-8")
    path.with_suffix(".json").write_text("{}", encoding="utf-8")
    with pytest.raises(ValueError, match="columns"):
        read_recording(path)
