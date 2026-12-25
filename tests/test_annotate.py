"""Annotation tool: the logic is pure, the window only draws it."""

from pathlib import Path

import numpy as np
import pytest

from data.annotate import Annotator, render
from data.annotations import read_rep_annotations, validate_rep_annotations
from posecoach.core import Landmark, PoseFrame

TIMES = [i * 100_000 for i in range(40)]  # 4 s at 10 images/s


def frames() -> list[PoseFrame]:
    points = tuple(Landmark(0.5, 0.1 + 0.02 * i, 0.0, 0.9) for i in range(33))
    return [PoseFrame(t, points, 480, 640) for t in TIMES]


def annotator(annotator_number: int = 1) -> Annotator:
    return Annotator("rec_x", frames(), annotator_number)


def test_marking_a_repetition() -> None:
    tool = annotator()
    tool.seek(5)
    tool.mark_start()
    tool.seek(20)
    tool.toggle_error("depth")
    tool.mark_end()
    (rep,) = tool.reps
    assert (rep.rep_index, rep.start_t, rep.end_t) == (1, 500_000, 2_000_000)
    assert rep.errors == ("depth",)


def test_an_end_before_the_start_is_refused() -> None:
    tool = annotator()
    tool.seek(20)
    tool.mark_start()
    tool.seek(10)
    with pytest.raises(ValueError, match="after"):
        tool.mark_end()
    with pytest.raises(ValueError, match="start"):
        annotator().mark_end()


def test_undo_removes_the_last_repetition_and_renumbers() -> None:
    tool = annotator()
    for start, end in ((2, 8), (10, 18)):
        tool.seek(start)
        tool.mark_start()
        tool.seek(end)
        tool.mark_end()
    tool.undo()
    assert [r.rep_index for r in tool.reps] == [1]


def test_error_codes_toggle_and_stay_in_the_closed_set() -> None:
    tool = annotator()
    tool.toggle_error("trunk")
    tool.toggle_error("trunk")
    assert tool.pending_errors == ()
    with pytest.raises(ValueError, match="unknown"):
        tool.toggle_error("deep")


def test_each_annotator_writes_her_own_score_column(tmp_path: Path) -> None:
    tool = annotator(annotator_number=2)
    tool.seek(2)
    tool.mark_start()
    tool.adjust_score(+5)
    tool.adjust_score(+5)
    tool.seek(8)
    tool.mark_end()
    path = tmp_path / "rec_x_annotations.csv"
    tool.save(path)
    (rep,) = read_rep_annotations(path)
    assert rep.scores == (None, 55.0)
    assert validate_rep_annotations(path, "rec_x", TIMES[-1]) == []


def test_resuming_an_existing_file_keeps_the_other_annotator(tmp_path: Path) -> None:
    path = tmp_path / "rec_x_annotations.csv"
    first = annotator(1)
    first.seek(2)
    first.mark_start()
    first.adjust_score(+5)
    first.adjust_score(+5)
    first.seek(8)
    first.mark_end()
    first.save(path)

    second = Annotator.resume(path, "rec_x", frames(), 2)
    assert len(second.reps) == 1
    second.select(0)
    second.adjust_score(+10)  # first press: 50
    second.adjust_score(+10)  # then +10
    second.save(path)
    (rep,) = read_rep_annotations(path)
    assert rep.scores == (55.0, 60.0)


def test_render_returns_an_image() -> None:
    tool = annotator()
    tool.seek(3)
    image = render(tool, angles=[170.0 - i for i in range(40)])
    assert image.dtype == np.uint8 and image.ndim == 3 and image.shape[2] == 3
