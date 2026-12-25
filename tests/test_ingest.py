"""Ingestion of the files exported by the Lab screen: copy, validate, never delete the source."""

import json
from pathlib import Path

from data.ingest import ingest
from tests.test_eval_counting import write_squats

SPLITS = {"train": ["s01"], "validation": [], "test": [], "external": []}


def test_a_valid_pair_is_copied_and_the_source_is_kept(tmp_path: Path) -> None:
    source, target = tmp_path / "in", tmp_path / "out"
    source.mkdir()
    write_squats(source, "rec_20261221_s01_squat_profil_mlkit", "s01", reps=3, expected=3)
    report = ingest(source, target, SPLITS, min_fps=20)
    assert report["accepted"] == ["rec_20261221_s01_squat_profil_mlkit.csv"]
    assert (target / "rec_20261221_s01_squat_profil_mlkit.json").exists()
    assert (source / "rec_20261221_s01_squat_profil_mlkit.csv").exists()


def test_an_unregistered_person_is_refused_and_not_copied(tmp_path: Path) -> None:
    source, target = tmp_path / "in", tmp_path / "out"
    source.mkdir()
    write_squats(source, "rec_20261221_s09_squat_profil_mlkit", "s09", reps=3, expected=3)
    report = ingest(source, target, SPLITS, min_fps=20)
    assert report["accepted"] == []
    assert "s09" in report["refused"]["rec_20261221_s09_squat_profil_mlkit.csv"][0]
    assert not target.exists() or not list(target.glob("*.csv"))


def test_an_existing_file_is_never_overwritten(tmp_path: Path) -> None:
    source, target = tmp_path / "in", tmp_path / "out"
    source.mkdir()
    target.mkdir()
    name = "rec_20261221_s01_squat_profil_mlkit"
    write_squats(source, name, "s01", reps=3, expected=3)
    (target / f"{name}.csv").write_text("old")
    report = ingest(source, target, SPLITS, min_fps=20)
    assert report["accepted"] == []
    assert "already" in report["refused"][f"{name}.csv"][0]
    assert (target / f"{name}.csv").read_text() == "old"


def test_a_csv_without_its_json_is_refused(tmp_path: Path) -> None:
    source, target = tmp_path / "in", tmp_path / "out"
    source.mkdir()
    write_squats(source, "rec_a_s01", "s01", reps=3, expected=3)
    (source / "rec_a_s01.json").unlink()
    report = ingest(source, target, SPLITS, min_fps=20)
    assert "rec_a_s01.csv" in report["refused"]
    assert json.dumps(report)  # the report is plain data
