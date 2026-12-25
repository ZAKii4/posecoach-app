"""The dress rehearsal of the filming day runs end to end on simulated people."""

from pathlib import Path

from eval.rehearsal import PEOPLE, SPLITS, main, rehearse


def test_every_step_runs_and_the_test_person_stays_out(tmp_path: Path) -> None:
    report = rehearse(tmp_path / "day")
    assert report["problems"] == []
    assert report["recordings"] == 4 * len(PEOPLE)
    assert report["performed_written"] == 4 * len(PEOPLE)
    # One test person, four series: held back everywhere until the final run.
    assert report["counting_held_back"] == 3  # the fourth is the shallow series
    assert report["posture_held_back"] == 4
    assert report["jumps_held_back"] == 1
    assert report["counting"]["people"] == len(PEOPLE) - len(SPLITS["test"])
    assert report["counting_shallow"] == len(PEOPLE)
    assert report["final_people"] == len(PEOPLE)
    assert set(report["posture"]) == {"depth", "trunk"}


def test_it_never_writes_into_data_nor_into_a_used_folder(tmp_path: Path) -> None:
    assert main([str(Path(__file__).resolve().parents[1] / "data" / "rehearsal")]) == 2
    (tmp_path / "x").write_text("")
    assert main([str(tmp_path)]) == 2
