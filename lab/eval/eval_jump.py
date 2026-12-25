"""V2: jump height of the app against the slow-motion reference counted by a second person.

Reference: a second phone films the feet at `fps_ralenti` images/s; the feet are in the air on
`images_vol` images (contact images excluded: counting the steps from the last contact to the next
one would add one image on average), so T = images_vol / fps_ralenti and h = g * T^2 / 8. The sheet
(`docs/templates/releve-sauts.csv`) has one row per jump: date, sujet, exercice, vue, faute, saut
(1, 2, ...), images_vol, fps_ralenti, fichier (optional), remarque. Jumps are paired in order
only when the app found as many jumps as the reference; otherwise the series is reported.
The frozen test people are held back unless `--include-test` (final evaluation only).

Run: PYTHONPATH=lab uv run python lab/eval/eval_jump.py SHEET [FOLDER] [--include-test]
"""

import json
import sys
from pathlib import Path
from typing import Any

from data.apply_counts import matches, read_sheet
from data.splits import RECORDINGS, REGISTRY, split_of
from posecoach.clean import Cleaner
from posecoach.core import load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.jump_height import GRAVITY, jump_height
from posecoach.recording import read_recording
from posecoach.reps import RepCounter

ROOT = Path(__file__).resolve().parents[2]


def reference_height(images: int, fps: float) -> float:
    """h = g * T^2 / 8 with T = images / fps, in metres."""
    flight = images / fps
    return GRAVITY * flight * flight / 8


def app_heights(path: Path, config: dict[str, Any]) -> list[float | None]:
    """Height of each counted jump, in order (None when the flight could not be measured)."""
    frames, context = read_recording(path)
    extractor, counter = FeatureExtractor(config["visibility_min"]), RepCounter(config)
    cleaner = Cleaner(config, context["exercise"])  # D1 guard + A1 filter, as in the app
    heights: list[float | None] = []
    for frame in frames:
        event = counter.update(extractor.process(cleaner.update(frame)), context["exercise"])
        if event is not None and event.counted:
            result = jump_height(event, config)
            heights.append(None if result is None else result.height_m)
    return heights


def evaluate(
    rows: list[dict[str, str]],
    folder: Path,
    config: dict[str, Any],
    splits: dict[str, Any],
    include_test: bool = False,
) -> dict[str, Any]:
    contexts = {p: json.loads(p.read_text()) for p in sorted(folder.glob("rec_*.json"))}
    series: dict[Path, list[dict[str, str]]] = {}
    errors: list[str] = []
    for number, row in enumerate(rows, start=2):
        images, fps = row.get("images_vol", ""), row.get("fps_ralenti", "")
        if images == "":
            continue  # not measured yet
        if not images.isdigit() or not fps.replace(".", "", 1).isdigit() or float(fps) <= 0:
            errors.append(f"line {number}: images_vol and fps_ralenti must be numbers")
            continue
        if row.get("fichier"):
            found = [p for p in contexts if p.stem == row["fichier"].removesuffix(".json")]
        else:
            found = [p for p, c in contexts.items() if matches(p, c, row)]
        if len(found) != 1:
            errors.append(f"line {number}: {len(found)} recordings match")
            continue
        series.setdefault(found[0], []).append(row)

    pairs: list[dict[str, Any]] = []
    held_back: list[str] = []
    for json_path, jumps in series.items():
        subject = str(contexts[json_path].get("subject"))
        if split_of(subject, splits) == "test" and not include_test:
            held_back.append(json_path.name)
            continue
        jumps = sorted(jumps, key=lambda r: int(r["saut"]))
        heights = app_heights(json_path.with_suffix(".csv"), config)
        if len(heights) != len(jumps):
            errors.append(
                f"{json_path.stem}: {len(jumps)} reference jumps, {len(heights)} in the app"
            )
            continue
        for row, height in zip(jumps, heights, strict=True):
            if height is None:
                errors.append(f"{json_path.stem} jump {row['saut']}: no flight measured")
                continue
            pairs.append(
                {
                    "file": json_path.stem,
                    "subject": subject,
                    "jump": int(row["saut"]),
                    "app_m": height,
                    "reference_m": reference_height(
                        int(row["images_vol"]), float(row["fps_ralenti"])
                    ),
                }
            )
    return {"pairs": pairs, "errors": errors, "held_back_test": held_back}


def summarize(pairs: list[dict[str, Any]]) -> dict[str, Any]:
    """Mean absolute error and mean signed error (app minus reference), in centimetres."""
    if not pairs:
        return {"jumps": 0}
    diffs = [100 * (p["app_m"] - p["reference_m"]) for p in pairs]
    return {
        "jumps": len(diffs),
        "people": len({p.get("subject") for p in pairs}),
        "mae_cm": sum(abs(d) for d in diffs) / len(diffs),
        "bias_cm": sum(diffs) / len(diffs),
        "max_abs_cm": max(abs(d) for d in diffs),
    }


def main(argv: list[str]) -> int:
    paths = [a for a in argv if not a.startswith("--")]
    if not paths:
        print(__doc__)
        return 2
    folder = Path(paths[1]) if len(paths) > 1 else ROOT / RECORDINGS
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    splits = json.loads((ROOT / REGISTRY).read_text())
    report = evaluate(read_sheet(Path(paths[0])), folder, config, splits, "--include-test" in argv)
    for pair in report["pairs"]:
        print(
            f"{pair['file']} jump {pair['jump']}: app {100 * pair['app_m']:.1f} cm, "
            f"reference {100 * pair['reference_m']:.1f} cm"
        )
    for error in report["errors"]:
        print("not scored:", error)
    if report["held_back_test"]:
        print("held back (frozen test):", ", ".join(report["held_back_test"]))
    summary = summarize(report["pairs"])
    if summary["jumps"]:
        print(
            f"{summary['jumps']} jumps, {summary['people']} people: "
            f"MAE {summary['mae_cm']:.1f} cm, bias {summary['bias_cm']:+.1f} cm, "
            f"max {summary['max_abs_cm']:.1f} cm"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
