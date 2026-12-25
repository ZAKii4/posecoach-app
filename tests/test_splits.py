"""The person registry protects the frozen test set (specification, section 7)."""

import json
from pathlib import Path

from data.splits import check_splits, freeze_test, split_of

SPLITS = {"train": ["s01", "s02"], "validation": ["s03"], "test": ["s04"], "external": ["s00"]}


def write(path: Path, splits: dict) -> Path:
    path.write_text(json.dumps(splits), encoding="utf-8")
    return path


def recording(folder: Path, name: str, subject: str, content: str = "t\n0\n") -> None:
    (folder / f"{name}.csv").write_text(content, encoding="utf-8")
    (folder / f"{name}.json").write_text(json.dumps({"subject": subject}), encoding="utf-8")


def test_a_correct_registry_has_no_error() -> None:
    assert check_splits(SPLITS, None) == []


def test_a_person_in_two_sets_is_reported() -> None:
    errors = check_splits(SPLITS | {"validation": ["s01", "s03"]}, None)
    assert len(errors) == 1 and "s01" in errors[0]


def test_a_first_name_is_refused() -> None:
    errors = check_splits(SPLITS | {"train": ["s01", "Amine"]}, None)
    assert len(errors) == 1 and "pseudonym" in errors[0]


def test_split_of_knows_every_set() -> None:
    assert [split_of(s, SPLITS) for s in ("s01", "s03", "s04", "s00", "s09")] == [
        "train",
        "validation",
        "test",
        "external",
        None,
    ]


def test_frozen_test_set_detects_a_change(tmp_path: Path) -> None:
    folder = tmp_path / "rec"
    folder.mkdir()
    recording(folder, "rec_a", "s04")
    recording(folder, "rec_train", "s01")
    registry = write(tmp_path / "splits.json", SPLITS)

    freeze_test(registry, folder)
    frozen = json.loads(registry.read_text(encoding="utf-8"))
    assert check_splits(frozen, folder) == []

    recording(folder, "rec_train", "s01", content="t\n0\n1\n")  # training data may change
    assert check_splits(frozen, folder) == []
    recording(folder, "rec_a", "s04", content="t\n0\n1\n")  # test data may not
    assert any("frozen" in error for error in check_splits(frozen, folder))
    recording(folder, "rec_b", "s04")  # nor grow
    assert any("frozen" in error for error in check_splits(frozen, folder))
