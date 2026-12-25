"""The filming day in one command, end to end on simulated people (rehearsal s91 to s96)."""

import json
from pathlib import Path

import pytest

from data.splits import freeze_test
from eval import shoot_day
from eval.rehearsal import simulate

ROOT = Path(__file__).resolve().parents[1]
TEST_PERSON = "s96"


def snapshot(folder: Path) -> dict[str, bytes]:
    return {p.name: p.read_bytes() for p in folder.iterdir()}


@pytest.fixture(scope="module")
def day(tmp_path_factory: pytest.TempPathFactory) -> dict:
    """The day of filming, the development run, the freeze and the final run, once."""
    base = tmp_path_factory.mktemp("day")
    folder = base / "recordings"
    paths = simulate(folder)
    common = [
        "--folder", str(folder), "--registry", str(paths["registry"]),
        "--counts", str(paths["sheet"]), "--jumps", str(paths["jump_sheet"]),
    ]  # fmt: skip
    registry = paths["registry"].read_text()
    project = snapshot(ROOT / "docs" / "results"), (ROOT / "data" / "splits.json").read_bytes()
    out = {"folder": folder, "paths": paths, "common": common, "base": base}
    out["refused"] = shoot_day.main(
        [*common, "--out", str(base / "early.md"), "--no-figures", "--final-after-freeze"]
    )
    out["dev_code"] = shoot_day.main([*common, "--out", str(base / "dev" / "dev.md")])
    out["dev"] = (base / "dev" / "dev.md").read_text(encoding="utf-8")
    out["figures"] = sorted(p.name for p in (base / "dev").glob("*.png"))
    out["registry_unchanged"] = paths["registry"].read_text() == registry
    freeze_test(paths["registry"], folder)
    before = snapshot(folder)
    out["final_code"] = shoot_day.main(
        [*common, "--out", str(base / "final.md"), "--no-figures", "--final-after-freeze"]
    )
    out["final"] = (base / "final.md").read_text(encoding="utf-8")
    out["recordings_unchanged"] = snapshot(folder) == before
    after = snapshot(ROOT / "docs" / "results"), (ROOT / "data" / "splits.json").read_bytes()
    out["project_unchanged"] = after == project
    return out


def test_the_development_run_works_and_freezes_nothing(day: dict) -> None:
    assert day["dev_code"] == 0
    assert day["registry_unchanged"]
    assert "DÉVELOPPEMENT" in day["dev"] and "Rien." in day["dev"]
    performed = [json.loads(p.read_text()).get("performed_reps") for p in
                 day["folder"].glob("rec_*.json")]  # fmt: skip
    assert performed and None not in performed


def test_the_test_person_is_nowhere_before_the_final_run(day: dict) -> None:
    people = next(line for line in day["dev"].splitlines() if line.startswith("- Personnes"))
    assert f"test : {TEST_PERSON}" in people
    assert TEST_PERSON not in day["dev"].replace(people, "")
    assert not any(TEST_PERSON in name for name in day["figures"])
    assert f"| {TEST_PERSON} | test | squat |" in day["final"]


def test_final_needs_a_freeze_done_before_and_changes_no_file(day: dict) -> None:
    assert day["refused"] == 2 and not (day["base"] / "early.md").exists()
    assert day["final_code"] == 0 and "ÉVALUATION FINALE" in day["final"]
    assert day["recordings_unchanged"]


def test_every_table_is_there(day: dict) -> None:
    for text in ("| Tous | 15 | 5 |", "| squat | `depth` |", "erreur absolue moyenne", "iPhone"):
        assert text in day["dev"]
    assert "| Tous | 18 | 6 |" in day["final"]


def test_figures_of_each_visible_person(day: dict) -> None:
    # squat: angle, biomechanics, details; jump: angle.
    assert len(day["figures"]) == 5 * 4


def test_a_trial_never_touches_the_project(day: dict) -> None:
    assert day["project_unchanged"]
    assert shoot_day.main(day["common"]) == 2  # no --out


def test_a_file_changed_after_the_freeze_stops_the_final_run(day: dict) -> None:
    victim = next(day["folder"].glob(f"rec_*_{TEST_PERSON}_*.csv"))
    content = victim.read_bytes()
    victim.write_bytes(content + b"\n")
    argv = [*day["common"], "--out", str(day["base"] / "x.md"), "--final-after-freeze"]
    try:
        assert shoot_day.main(argv) == 2
    finally:
        victim.write_bytes(content)


def test_an_empty_folder_gives_placeholders_not_numbers(tmp_path: Path) -> None:
    (tmp_path / "empty").mkdir()
    out = tmp_path / "out.md"
    argv = ["--folder", str(tmp_path / "empty"), "--out", str(out)]
    assert shoot_day.main(argv) == 0
    text = out.read_text(encoding="utf-8")
    assert text.count("À MESURER AU TOURNAGE") >= 5


def test_a_short_count_on_one_line_is_reported(tmp_path: Path) -> None:
    paths = simulate(tmp_path / "r")
    sheet = paths["jump_sheet"]
    lines = sheet.read_text().splitlines()
    sheet.write_text("\n".join([lines[0], lines[1]]) + "\n")  # one jump out of three
    out = tmp_path / "out.md"
    code = shoot_day.main(
        ["--folder", str(tmp_path / "r"), "--registry", str(paths["registry"]),
         "--counts", str(paths["sheet"]), "--jumps", str(sheet), "--out", str(out),
         "--no-figures"]
    )  # fmt: skip
    assert code == 1 and "relevé des sauts" in out.read_text(encoding="utf-8")


def test_percent_uses_wilson_and_a_french_comma() -> None:
    assert shoot_day.percent(28, 30) == "28/30 = 93,3 % [78,7 ; 98,2]"
    assert shoot_day.percent(0, 0) == "n/a"
