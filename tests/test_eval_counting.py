"""Counting evaluation on recordings with an announced number of repetitions."""

import json
import math
from pathlib import Path

from eval.eval_counting import evaluate_folder
from posecoach.core import load_thresholds
from posecoach.recording import header

ROOT = Path(__file__).resolve().parents[1]
CONFIG = load_thresholds(ROOT / "config" / "thresholds.json")


def write_squats(folder: Path, name: str, subject: str, reps: int, expected: int | None) -> None:
    """A synthetic profile skeleton squatting `reps` times at 25 images/s."""
    fps, period = 25, 50
    rows = []
    for i in range(reps * period + 2 * fps):
        moving = fps <= i < fps + reps * period
        phase = (1 - math.cos(2 * math.pi * (i - fps) / period)) / 2 if moving else 0.0
        knee = math.radians(175 - 90 * phase)  # 175 deg standing, 85 deg at the bottom
        # Hip and knee on a horizontal line: the angle at the knee is then exactly `knee`.
        ankle_x = 0.7 + 0.2 * math.cos(math.pi - knee)
        ankle_y = 0.5 + 0.2 * math.sin(math.pi - knee)
        pts = [[0.5, 0.2, 0.0, 1.0] for _ in range(33)]
        pts[11] = pts[12] = [0.5, 0.3, 0.0, 1.0]
        pts[23] = pts[24] = [0.5, 0.5, 0.0, 1.0]
        pts[25] = pts[26] = [0.7, 0.5, 0.0, 1.0]
        pts[27] = pts[28] = [ankle_x, ankle_y, 0.0, 1.0]
        rows.append([i * 1_000_000 // fps] + [v for p in pts for v in p])
    body = "\n".join(",".join(map(str, r)) for r in rows)
    (folder / f"{name}.csv").write_text(",".join(header()) + "\n" + body + "\n")
    context = {
        "subject": subject,
        "exercise": "squat",
        "view": "profil",
        "source": "mlkit",
        "device": "iPhone",
        "fps": fps,
        "consent": True,
        "width": 480,
        "height": 640,
    }
    if expected is not None:
        context["expected_reps"] = expected
    (folder / f"{name}.json").write_text(json.dumps(context))


def test_series_without_a_reference_are_listed_not_scored(tmp_path: Path) -> None:
    write_squats(tmp_path, "a", "s01", reps=3, expected=None)
    report = evaluate_folder(
        tmp_path, CONFIG, splits={"train": [], "validation": [], "test": [], "external": []}
    )
    assert report["scored"] == []
    assert report["without_reference"] == ["a.csv"]


def test_the_frozen_test_people_are_never_scored_by_default(tmp_path: Path) -> None:
    write_squats(tmp_path, "a", "s01", reps=3, expected=3)
    write_squats(tmp_path, "b", "s02", reps=3, expected=3)
    splits = {"train": ["s01"], "validation": [], "test": ["s02"], "external": []}
    report = evaluate_folder(tmp_path, CONFIG, splits)
    assert [row["file"] for row in report["scored"]] == ["a.csv"]
    assert report["held_back_test"] == ["b.csv"]
    final = evaluate_folder(tmp_path, CONFIG, splits, include_test=True)
    assert {row["file"] for row in final["scored"]} == {"a.csv", "b.csv"}


def test_a_perfect_series_has_no_error(tmp_path: Path) -> None:
    write_squats(tmp_path, "a", "s01", reps=5, expected=5)
    splits = {"train": ["s01"], "validation": [], "test": [], "external": []}
    row = evaluate_folder(tmp_path, CONFIG, splits)["scored"][0]
    assert (row["predicted"], row["expected"]) == (5, 5)


def test_the_counted_reps_replace_the_announced_ones(tmp_path: Path) -> None:
    # Announced 4, the person actually did 3 (counted by a second person): the reference is 3.
    write_squats(tmp_path, "a", "s01", reps=3, expected=4)
    context = json.loads((tmp_path / "a.json").read_text())
    (tmp_path / "a.json").write_text(json.dumps(context | {"performed_reps": 3}))
    splits = {"train": ["s01"], "validation": [], "test": [], "external": []}
    row = evaluate_folder(tmp_path, CONFIG, splits)["scored"][0]
    assert row["expected"] == 3 and row["reference"] == "performed_reps"
    assert row["predicted"] == 3


def test_without_a_count_the_announced_number_is_the_reference(tmp_path: Path) -> None:
    write_squats(tmp_path, "a", "s01", reps=3, expected=3)
    splits = {"train": ["s01"], "validation": [], "test": [], "external": []}
    row = evaluate_folder(tmp_path, CONFIG, splits)["scored"][0]
    assert row["reference"] == "expected_reps"


def test_a_sheet_left_in_the_folder_is_not_a_recording(tmp_path: Path) -> None:
    # Found by the rehearsal: the counting sheet dropped next to the recordings crashed the run.
    write_squats(tmp_path, "a", "s01", reps=3, expected=3)
    (tmp_path / "feuille-comptage.csv").write_text("date;sujet\n;s01\n")
    report = evaluate_folder(
        tmp_path, CONFIG, splits={"train": ["s01"], "validation": [], "test": [], "external": []}
    )
    assert [r["file"] for r in report["scored"]] == ["a.csv"]


def test_a_scripted_shallow_series_is_scored_in_posture_not_in_counting(tmp_path: Path) -> None:
    # Found by the rehearsal: the app refuses shallow squats on purpose; scoring them as
    # missed repetitions would blame the counter for doing its job.
    write_squats(tmp_path, "a", "s01", reps=3, expected=3)
    write_squats(tmp_path, "b", "s01", reps=3, expected=3)
    context = json.loads((tmp_path / "b.json").read_text())
    (tmp_path / "b.json").write_text(json.dumps({**context, "scripted_fault": "depth"}))
    report = evaluate_folder(
        tmp_path, CONFIG, splits={"train": ["s01"], "validation": [], "test": [], "external": []}
    )
    assert [r["file"] for r in report["scored"]] == ["a.csv"]
    assert report["shallow_by_design"] == ["b.csv"]
    # A correct series of an exercise without a shallow code (jump squat) stays scored.
    context = json.loads((tmp_path / "a.json").read_text())
    (tmp_path / "a.json").write_text(json.dumps({**context, "exercise": "jump_squat"}))
    report = evaluate_folder(
        tmp_path, CONFIG, splits={"train": ["s01"], "validation": [], "test": [], "external": []}
    )
    assert [r["file"] for r in report["scored"]] == ["a.csv"]
