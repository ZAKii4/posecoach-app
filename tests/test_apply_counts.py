"""Tests for lab/data/apply_counts.py: the counting sheet fills `performed_reps`."""

import json
from pathlib import Path

from data.apply_counts import apply_counts, read_sheet

HEADER = "date;sujet;exercice;vue;faute;reps_annoncees;reps_faites;fichier;remarque\n"


def recording(folder: Path, name: str, fault: str | None = None, **extra) -> Path:
    parts = name.split("_")  # rec_<date>_<subject>_<exercise>_<view>_<source>
    context = {"subject": parts[2], "exercise": parts[3], "view": parts[4], "expected_reps": 8}
    if fault:
        context["scripted_fault"] = fault
    path = folder / f"{name}.json"
    path.write_text(json.dumps(context | extra))
    return path


def sheet(tmp_path: Path, *rows: str) -> Path:
    path = tmp_path / "feuille.csv"
    path.write_text(HEADER + "".join(r + "\n" for r in rows), encoding="utf-8")
    return path


def test_a_matching_row_writes_performed_reps(tmp_path: Path) -> None:
    rec = recording(tmp_path, "rec_20261223_s02_squat_profil_mlkit", fault="depth")
    rows = read_sheet(sheet(tmp_path, "2026-12-23;s02;squat;profil;depth;8;7;;une de moins"))
    errors = apply_counts(rows, tmp_path)
    assert errors == []
    data = json.loads(rec.read_text())
    assert data["performed_reps"] == 7 and data["expected_reps"] == 8  # nothing else changes


def test_no_fault_is_written_aucune(tmp_path: Path) -> None:
    rec = recording(tmp_path, "rec_20261223_s02_squat_profil_mlkit")
    apply_counts(read_sheet(sheet(tmp_path, "2026-12-23;s02;squat;profil;aucune;8;8;;")), tmp_path)
    assert json.loads(rec.read_text())["performed_reps"] == 8


def test_comma_separated_sheets_are_read_too(tmp_path: Path) -> None:
    path = tmp_path / "feuille.csv"
    path.write_text(HEADER.replace(";", ",") + "2026-12-23,s02,squat,profil,aucune,8,8,,\n")
    assert read_sheet(path)[0]["reps_faites"] == "8"


def test_a_retake_needs_the_file_name(tmp_path: Path) -> None:
    recording(tmp_path, "rec_20261223_s02_squat_profil_mlkit")
    retake = recording(tmp_path, "rec_20261223_s02_squat_profil_mlkit_2")
    rows = read_sheet(sheet(tmp_path, "2026-12-23;s02;squat;profil;aucune;8;8;;"))
    errors = apply_counts(rows, tmp_path)
    assert len(errors) == 1 and "2 recordings" in errors[0]
    rows = read_sheet(
        sheet(
            tmp_path,
            "2026-12-23;s02;squat;profil;aucune;8;6;rec_20261223_s02_squat_profil_mlkit_2;",
        )
    )
    assert apply_counts(rows, tmp_path) == []
    assert json.loads(retake.read_text())["performed_reps"] == 6


def test_no_match_and_bad_numbers_are_reported_and_nothing_is_written(tmp_path: Path) -> None:
    rec = recording(tmp_path, "rec_20261223_s02_squat_profil_mlkit")
    rows = read_sheet(
        sheet(
            tmp_path,
            "2026-12-23;s03;squat;profil;aucune;8;8;;",
            "2026-12-23;s02;squat;profil;aucune;8;huit;;",
        )
    )
    errors = apply_counts(rows, tmp_path)
    assert len(errors) == 2
    assert "performed_reps" not in json.loads(rec.read_text())


def test_an_empty_count_is_skipped(tmp_path: Path) -> None:
    rec = recording(tmp_path, "rec_20261223_s02_squat_profil_mlkit")
    assert (
        apply_counts(
            read_sheet(sheet(tmp_path, "2026-12-23;s02;squat;profil;aucune;8;;;")), tmp_path
        )
        == []
    )
    assert "performed_reps" not in json.loads(rec.read_text())


def test_a_different_existing_count_is_not_overwritten_without_force(tmp_path: Path) -> None:
    rec = recording(tmp_path, "rec_20261223_s02_squat_profil_mlkit", performed_reps=5)
    rows = read_sheet(sheet(tmp_path, "2026-12-23;s02;squat;profil;aucune;8;7;;"))
    assert len(apply_counts(rows, tmp_path)) == 1
    assert json.loads(rec.read_text())["performed_reps"] == 5
    assert apply_counts(rows, tmp_path, force=True) == []
    assert json.loads(rec.read_text())["performed_reps"] == 7


def test_dry_run_writes_nothing(tmp_path: Path) -> None:
    rec = recording(tmp_path, "rec_20261223_s02_squat_profil_mlkit")
    rows = read_sheet(sheet(tmp_path, "2026-12-23;s02;squat;profil;aucune;8;8;;"))
    assert apply_counts(rows, tmp_path, dry_run=True) == []
    assert "performed_reps" not in json.loads(rec.read_text())


def test_the_four_dips_series_are_not_mixed_up(tmp_path: Path) -> None:
    faults = (None, "rom_bottom", "rom_top", "trunk")
    files = [
        recording(tmp_path, f"rec_20261228_s03_dips_profil_mlkit_{k}", fault=fault)
        for k, fault in enumerate(faults)
    ]
    rows = [
        f"2026-12-28;s03;dips;profil;{fault or 'aucune'};8;{5 + k};;"
        for k, fault in enumerate(faults)
    ]
    assert apply_counts(read_sheet(sheet(tmp_path, *rows)), tmp_path) == []
    assert [json.loads(f.read_text())["performed_reps"] for f in files] == [5, 6, 7, 8]
