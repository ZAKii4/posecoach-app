"""Annotation files (design document, 3.3) and their checks."""

from pathlib import Path

import pytest

from data.annotations import (
    read_event_annotations,
    read_rep_annotations,
    validate_event_annotations,
    validate_rep_annotations,
)

HEADER = "rec_id,rep_index,start_t,end_t,errors,score_a1,score_a2\n"


def reps(tmp_path: Path, rows: str) -> Path:
    path = tmp_path / "rec_x_annotations.csv"
    path.write_text(HEADER + rows, encoding="utf-8")
    return path


def check(path: Path, duration_us: int = 10_000_000) -> list[str]:
    return validate_rep_annotations(path, rec_id="rec_x", duration_us=duration_us)


def test_good_annotations(tmp_path: Path) -> None:
    path = reps(
        tmp_path, "rec_x,1,1000000,3000000,,80,75\nrec_x,2,3500000,6000000,depth|trunk,40,\n"
    )
    assert check(path) == []
    first, second = read_rep_annotations(path)
    assert first.errors == () and first.scores == (80.0, 75.0)
    assert second.errors == ("depth", "trunk") and second.scores == (40.0, None)


@pytest.mark.parametrize(
    ("row", "expected"),
    [
        ("rec_x,1,3000000,1000000,,,", "start_t"),
        ("rec_x,1,1000000,3000000,deep,,", "unknown error code"),
        ("rec_x,1,1000000,3000000,,120,", "score"),
        ("rec_x,1,1000000,20000000,,,", "recording"),
        ("rec_y,1,1000000,3000000,,,", "rec_id"),
        ("rec_x,2,1000000,3000000,,,", "rep_index"),
    ],
)
def test_each_fault_is_reported(tmp_path: Path, row: str, expected: str) -> None:
    errors = check(reps(tmp_path, row + "\n"))
    assert len(errors) == 1 and expected in errors[0]


def test_overlapping_repetitions_are_reported(tmp_path: Path) -> None:
    path = reps(tmp_path, "rec_x,1,1000000,3000000,,,\nrec_x,2,2000000,4000000,,,\n")
    assert any("overlap" in error for error in check(path))


def test_event_annotations(tmp_path: Path) -> None:
    path = tmp_path / "events.csv"
    path.write_text(
        "rec_id,event,start_t,end_t\nrec_x,fall,1000000,2000000\nrec_x,sit,4000000,5000000\n",
        encoding="utf-8",
    )
    assert validate_event_annotations(path, "rec_x", 10_000_000) == []
    assert [e.event for e in read_event_annotations(path)] == ["fall", "sit"]
    path.write_text("rec_id,event,start_t,end_t\nrec_x,jump,1,2\n", encoding="utf-8")
    assert "unknown event" in validate_event_annotations(path, "rec_x", 10_000_000)[0]
