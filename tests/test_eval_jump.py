"""Tests for lab/eval/eval_jump.py: app jump heights against the slow-motion reference."""

import json
from pathlib import Path

import pytest

from eval.eval_jump import app_heights, evaluate, reference_height, summarize
from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.recording import write_recording

ROOT = Path(__file__).resolve().parents[1]
CONFIG = load_thresholds(ROOT / "config" / "thresholds.json")
SPLITS = {"train": ["s02"], "validation": [], "test": ["s03"], "external": []}


def test_reference_height_worked_example() -> None:
    # 120 images at 240 images/s = 0.5 s of flight -> 9.80665 * 0.25 / 8 = 0.306 m
    assert reference_height(120, 240) == pytest.approx(0.30646, abs=1e-4)


def write_fixture_jumps(folder: Path, subject: str) -> Path:
    """The Python parity scenario `jump_squat` (2 jumps), written as a recording."""
    fixture = json.loads((ROOT / "app/test/fixtures/parity.json").read_text())
    frames = []
    for t, points in fixture["scenarios"]["jump_squat"]["frames"]:
        if points:
            landmarks = tuple(Landmark(x, y, 0.0, v) for x, y, v in points)
            frames.append(PoseFrame(t, landmarks, fixture["width"], fixture["height"]))
    context = {
        "subject": subject,
        "exercise": "jump_squat",
        "view": "profil",
        "source": "mlkit",
        "device": "test",
        "fps": 25,
        "consent": True,
        "width": fixture["width"],
        "height": fixture["height"],
    }
    path = folder / f"rec_20261223_{subject}_jump_squat_profil_mlkit.csv"
    write_recording(path, frames, context)
    return path


def rows(subject: str, *frames: int) -> list[dict[str, str]]:
    return [
        {
            "date": "2026-12-23",
            "sujet": subject,
            "exercice": "jump_squat",
            "vue": "profil",
            "faute": "aucune",
            "saut": str(i + 1),
            "images_vol": str(n),
            "fps_ralenti": "240",
            "fichier": "",
        }
        for i, n in enumerate(frames)
    ]


def test_app_heights_of_the_fixture_match_the_parity_values(tmp_path: Path) -> None:
    path = write_fixture_jumps(tmp_path, "s02")
    fixture = json.loads((ROOT / "app/test/fixtures/parity.json").read_text())
    want = [r["jump"]["height_m"] for r in fixture["scenarios"]["jump_squat"]["expected"]["reps"]]
    assert app_heights(path, CONFIG) == pytest.approx(want, abs=1e-6)


def test_pairs_jumps_in_order_and_reports_the_error_in_cm(tmp_path: Path) -> None:
    write_fixture_jumps(tmp_path, "s02")
    report = evaluate(rows("s02", 120, 118), tmp_path, CONFIG, SPLITS)
    assert report["errors"] == [] and len(report["pairs"]) == 2
    first = report["pairs"][0]
    assert first["reference_m"] == pytest.approx(reference_height(120, 240))
    summary = summarize(report["pairs"])
    assert summary["jumps"] == 2 and summary["mae_cm"] >= 0


def test_a_different_number_of_jumps_is_not_paired(tmp_path: Path) -> None:
    write_fixture_jumps(tmp_path, "s02")
    report = evaluate(rows("s02", 120, 118, 117), tmp_path, CONFIG, SPLITS)
    assert report["pairs"] == [] and "3 reference jumps, 2 in the app" in report["errors"][0]


def test_the_frozen_test_person_is_held_back_by_default(tmp_path: Path) -> None:
    write_fixture_jumps(tmp_path, "s03")
    report = evaluate(rows("s03", 120, 118), tmp_path, CONFIG, SPLITS)
    assert report["pairs"] == [] and report["held_back_test"]
    report = evaluate(rows("s03", 120, 118), tmp_path, CONFIG, SPLITS, include_test=True)
    assert len(report["pairs"]) == 2


def test_summary_of_known_pairs() -> None:
    pairs = [{"app_m": 0.30, "reference_m": 0.28}, {"app_m": 0.25, "reference_m": 0.27}]
    summary = summarize(pairs)
    assert summary["mae_cm"] == pytest.approx(2.0)
    assert summary["bias_cm"] == pytest.approx(0.0)


def test_empty_rows_are_skipped_and_bad_numbers_reported(tmp_path: Path) -> None:
    write_fixture_jumps(tmp_path, "s02")
    sheet = rows("s02", 120, 118)
    blank = dict(sheet[0], saut="3", images_vol="")
    bad = dict(sheet[0], saut="4", images_vol="douze")
    report = evaluate([*sheet, blank], tmp_path, CONFIG, SPLITS)
    assert report["errors"] == [] and len(report["pairs"]) == 2
    report = evaluate([*sheet, bad], tmp_path, CONFIG, SPLITS)
    assert any("images_vol" in e for e in report["errors"])
