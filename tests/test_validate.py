"""Each import check of lab/data/validate.py, with a faulty file."""

from pathlib import Path

from data.validate import validate_recording
from posecoach.core import Landmark, PoseFrame
from posecoach.recording import write_recording

CONTEXT = {
    "subject": "s01",
    "exercise": "squat",
    "view": "profil",
    "source": "mediapipe",
    "device": "test",
    "fps": 30,
    "consent": True,
    "width": 320,
    "height": 240,
}


def recording(tmp_path: Path, step_us: int = 33_333, visibility: float = 0.9) -> Path:
    points = tuple(Landmark(0.5, 0.5, 0.0, visibility) for _ in range(33))
    frames = [PoseFrame(i * step_us, points, 320, 240) for i in range(10)]
    path = tmp_path / "rec.csv"
    write_recording(path, frames, CONTEXT)
    return path


def test_good_recording_has_no_error(tmp_path: Path) -> None:
    assert validate_recording(recording(tmp_path), min_fps=20) == []


def test_low_frame_rate_is_reported(tmp_path: Path) -> None:
    errors = validate_recording(recording(tmp_path, step_us=100_000), min_fps=20)
    assert len(errors) == 1 and "10.0" in errors[0]


def test_visibility_outside_range_is_reported(tmp_path: Path) -> None:
    errors = validate_recording(recording(tmp_path, visibility=1.5), min_fps=20)
    assert len(errors) == 1 and "visibility" in errors[0]


def test_unreadable_file_is_reported(tmp_path: Path) -> None:
    path = recording(tmp_path)
    path.write_text("t,x0\n0,1\n", encoding="utf-8")
    errors = validate_recording(path, min_fps=20)
    assert len(errors) == 1 and "columns" in errors[0]


def test_unregistered_person_is_reported(tmp_path: Path) -> None:
    path = recording(tmp_path)
    splits = {"train": ["s02"], "validation": [], "test": [], "external": []}
    errors = validate_recording(path, min_fps=20, splits=splits)
    assert len(errors) == 1 and "s01" in errors[0]
    assert validate_recording(path, 20, splits | {"train": ["s01"]}) == []


def with_context(tmp_path: Path, **extra: object) -> Path:
    import json

    path = recording(tmp_path)
    path.with_suffix(".json").write_text(json.dumps(CONTEXT | extra), encoding="utf-8")
    return path


def test_unknown_exercise_and_bad_scenario_fields_are_reported(tmp_path: Path) -> None:
    assert validate_recording(with_context(tmp_path, expected_reps=8), 20) == []
    assert validate_recording(with_context(tmp_path, scripted_fault="depth"), 20) == []
    assert validate_recording(with_context(tmp_path, performed_reps=7), 20) == []
    for extra, expected in (
        ({"exercise": "lunge"}, "exercise"),
        ({"expected_reps": -1}, "expected_reps"),
        ({"expected_reps": "8"}, "expected_reps"),
        ({"scripted_fault": "deep"}, "scripted_fault"),
        ({"performed_reps": -1}, "performed_reps"),
        ({"performed_reps": "7"}, "performed_reps"),
        ({"performed_reps": True}, "performed_reps"),
    ):
        errors = validate_recording(with_context(tmp_path, **extra), 20)
        assert len(errors) == 1 and expected in errors[0], extra


def test_python_and_dart_know_the_same_exercises_and_codes() -> None:
    import re

    from data.annotations import ERROR_CODES
    from data.validate import EXERCISES

    source = (Path(__file__).resolve().parents[1] / "app/lib/core/recording.dart").read_text()

    def dart_list(name: str) -> list[str]:
        body = re.search(rf"const {name} = \[(.*?)\];", source, re.S).group(1)
        return re.findall(r"'([a-z_]+)'", body)

    assert dart_list("recordableExercises") == [e for e in EXERCISES if e != "adl"]
    assert dart_list("errorCodes") == list(ERROR_CODES)


def test_camera_lens_is_optional_but_checked(tmp_path: Path) -> None:
    assert validate_recording(with_context(tmp_path, camera_lens="front"), 20) == []
    assert "camera_lens" in validate_recording(with_context(tmp_path, camera_lens="side"), 20)[0]
