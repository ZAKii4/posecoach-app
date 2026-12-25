"""Slow-motion jump tool: pure functions, the sheet, and the whole window loop on a fake video."""

import random
from pathlib import Path

import cv2
import numpy as np
import pytest

from data import measure_slowmo_jumps as tool
from data.apply_counts import read_sheet
from eval.eval_jump import reference_height
from posecoach.jump_height import GRAVITY

LIMITS = {"min_flight_s": 0.15, "max_flight_s": 0.9}


def row(**changes: str) -> dict[str, str]:
    base = {
        "date": "2026-12-28", "sujet": "s01", "exercice": "jump_squat", "vue": "profil",
        "faute": "aucune", "saut": "1", "images_vol": "100", "fps_ralenti": "240", "fichier": "",
    }  # fmt: skip
    return base | changes


def test_the_contact_images_are_not_in_the_air() -> None:
    assert tool.flight_images(10, 131) == 120
    for landing in (10, 11, 5):
        with pytest.raises(ValueError):
            tool.flight_images(10, landing)


def test_counting_the_images_in_the_air_is_unbiased() -> None:
    """Real flights at a random phase: steps between contacts are one image too long."""
    rng = random.Random(0)
    in_air, steps = [], []
    for _ in range(4000):
        start, flight = rng.uniform(5, 6), 240 * rng.uniform(0.4, 0.5)
        takeoff, landing = int(start), int(np.ceil(start + flight))
        in_air.append(tool.flight_images(takeoff, landing) - flight)
        steps.append(landing - takeoff - flight)
    assert abs(np.mean(in_air)) < 0.05
    assert abs(np.mean(steps) - 1) < 0.05


def test_height_is_the_one_of_the_evaluation() -> None:
    assert tool.height_m(120, 240) == pytest.approx(GRAVITY * 0.25 / 8)
    assert tool.height_m(97, 240) == pytest.approx(reference_height(97, 240))


def test_one_image_changes_a_30_cm_jump_by_half_a_centimetre() -> None:
    error = tool.one_image_error_m(120, 240)
    assert error == pytest.approx((tool.height_m(121, 240) - tool.height_m(119, 240)) / 2)
    assert 100 * error == pytest.approx(0.51, abs=0.01)


def test_rate_of_the_camera() -> None:
    assert tool.slow_fps(239.76, None, 100) == 240
    assert tool.slow_fps(30, 240, 100) == 240
    for container, given in ((30, None), (float("nan"), None), (240, 0)):
        with pytest.raises(ValueError):
            tool.slow_fps(container, given, 100)


def test_the_sheet_keeps_the_other_rows(tmp_path: Path) -> None:
    sheet = tmp_path / "releve.csv"
    original = tool.SHEET.read_text(encoding="utf-8")
    sheet.write_text(original, encoding="utf-8")
    assert tool.update_sheet(sheet, row(sujet="s02", saut="3")) is None
    before, after = original.splitlines(), sheet.read_text(encoding="utf-8").splitlines()
    changed = [i for i, (a, b) in enumerate(zip(before, after, strict=True)) if a != b]
    assert len(changed) == 1
    assert after[changed[0]] == "2026-12-28;s02;jump_squat;profil;aucune;3;100;240;;"


def test_measuring_again_replaces_and_gives_the_old_value_back(tmp_path: Path) -> None:
    sheet = tmp_path / "releve.csv"
    tool.update_sheet(sheet, row())
    old = tool.update_sheet(sheet, row(images_vol="101"))
    assert old is not None and old["images_vol"] == "100"
    assert [r["images_vol"] for r in read_sheet(sheet)] == ["101"]


def test_another_day_is_another_row_and_remarks_stay(tmp_path: Path) -> None:
    sheet = tmp_path / "releve.csv"
    tool.update_sheet(sheet, row(remarque="pied gauche"))
    tool.update_sheet(sheet, row(images_vol="90"))
    tool.update_sheet(sheet, row(date="2026-12-29"))
    rows = read_sheet(sheet)
    assert [r["date"] for r in rows] == ["2026-12-28", "2026-12-29"]
    assert rows[0]["remarque"] == "pied gauche"


def test_an_unknown_sheet_is_left_alone(tmp_path: Path) -> None:
    sheet = tmp_path / "autre.csv"
    sheet.write_text("a;b\n1;2\n")
    with pytest.raises(ValueError):
        tool.update_sheet(sheet, row())
    assert sheet.read_text() == "a;b\n1;2\n"


def test_marker_moves_marks_and_goes_to_the_next_jump() -> None:
    marker = tool.Marker(length=300, fps=240)
    marker.move(-5)
    assert marker.position == 0
    marker.move(1000)
    assert marker.position == 299
    with pytest.raises(ValueError):
        marker.validate(LIMITS)
    marker.takeoff, marker.landing = 20, 141
    assert marker.validate(LIMITS) == 120
    assert (marker.jump, marker.takeoff, marker.landing) == (2, None, None)
    marker.takeoff, marker.landing = 20, 25  # 17 ms: a mistake
    with pytest.raises(ValueError):
        marker.validate(LIMITS)
    assert marker.jump == 2


def test_keys() -> None:
    assert [tool.action(k) for k in (63234, 63235, ord("a"), ord("D"), 32, 13)] == [
        "-1", "+1", "-10", "+10", "play", "save",
    ]  # fmt: skip
    assert tool.action(ord("t")) == tool.action(ord("1")) == "takeoff"
    assert tool.action(-1) is None


def test_whole_loop_on_a_video(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    video = tmp_path / "pieds.avi"
    writer = cv2.VideoWriter(str(video), cv2.VideoWriter_fourcc(*"MJPG"), 240, (320, 180))
    for i in range(150):
        writer.write(np.full((180, 320, 3), i, np.uint8))
    writer.release()
    images, fps = tool.read_video(video, 160)
    assert (len(images), round(fps)) == (150, 240)

    keys = [ord("d"), ord("1"), *[ord("d")] * 10, 63235, ord("2"), 13, ord("q")]
    monkeypatch.setattr(tool.cv2, "imshow", lambda *_: None)
    monkeypatch.setattr(tool.cv2, "destroyAllWindows", lambda: None)
    monkeypatch.setattr(tool.cv2, "waitKeyEx", lambda _: keys.pop(0))
    sheet = tmp_path / "releve.csv"
    argv = [str(video), "--subject", "s02", "--date", "2026-12-28", "--sheet", str(sheet)]
    assert tool.main(argv) == 0
    (saved,) = read_sheet(sheet)
    assert (saved["sujet"], saved["saut"], saved["images_vol"]) == ("s02", "1", "100")


def test_a_30_fps_file_is_refused(tmp_path: Path) -> None:
    video = tmp_path / "aplatie.avi"
    writer = cv2.VideoWriter(str(video), cv2.VideoWriter_fourcc(*"MJPG"), 30, (64, 64))
    writer.write(np.zeros((64, 64, 3), np.uint8))
    writer.release()
    assert tool.main([str(video), "--subject", "s01"]) == 1
