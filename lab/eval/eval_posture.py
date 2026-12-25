"""F4: precision and recall of each error code against the scripted fault of the series.

Reference: `scripted_fault` in the JSON (the volunteer was asked to make that error), `None`
meaning a correct series. Nobody judges the posture on the model's own skeleton: that would be
circular. Every repetition of a series carries the series label.

Run: PYTHONPATH=lab uv run python lab/eval/eval_posture.py [FOLDER] [--include-test]
"""

import json
import sys
from pathlib import Path
from typing import Any

from data.annotations import ERROR_CODES
from data.splits import RECORDINGS, REGISTRY, split_of
from eval.eval_fall import wilson
from posecoach.clean import Cleaner
from posecoach.core import load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.form import FormChecker
from posecoach.recording import read_recording
from posecoach.reps import RepCounter

ROOT = Path(__file__).resolve().parents[2]


def score_codes(
    reps: list[tuple[str | None, set[str]]], codes: tuple[str, ...] = ERROR_CODES
) -> dict[str, dict[str, Any]]:
    """Counts and rates per code. A rate with no case behind it is None, never 0."""
    scores: dict[str, dict[str, Any]] = {}
    for code in codes:
        tp = sum(fault == code and code in found for fault, found in reps)
        fn = sum(fault == code and code not in found for fault, found in reps)
        fp = sum(fault != code and code in found for fault, found in reps)
        scores[code] = {
            "tp": tp,
            "fp": fp,
            "fn": fn,
            "precision": tp / (tp + fp) if tp + fp else None,
            "recall": tp / (tp + fn) if tp + fn else None,
        }
    return scores


def detect(path: Path, config: dict[str, Any]) -> tuple[list[set[str]], dict[str, Any]]:
    """Codes found on each attempt of a recording (counted or not)."""
    frames, context = read_recording(path)
    extractor = FeatureExtractor(config["visibility_min"])
    cleaner = Cleaner(config, context["exercise"])  # D1 guard + A1 filter, as in the app
    counter = RepCounter(config)
    checker = FormChecker(config, context["view"])
    found: list[set[str]] = []
    for frame in frames:
        event = counter.update(extractor.process(cleaner.update(frame)), context["exercise"])
        if event is not None:
            codes = set(event.errors) | set(
                checker.check(list(event.features), context["exercise"])
            )
            found.append(codes)
    return found, context


def evaluate_folder(
    folder: Path, config: dict[str, Any], splits: dict[str, Any], include_test: bool = False
) -> dict[str, Any]:
    """(exercise, scripted fault, codes found) of each repetition, and the files left out."""
    report: dict[str, Any] = {"reps": [], "held_back_test": [], "without_scenario": []}
    for path in sorted(folder.glob("*.csv")):
        if not path.with_suffix(".json").exists():
            continue  # a sheet or another file, not a recording
        context = json.loads(path.with_suffix(".json").read_text(encoding="utf-8"))
        if split_of(str(context["subject"]), splits) == "test" and not include_test:
            report["held_back_test"].append(path.name)
        elif "scripted_fault" not in context and "expected_reps" not in context:
            report["without_scenario"].append(path.name)
        else:
            found, _ = detect(path, config)
            fault = context.get("scripted_fault")
            report["reps"] += [(context["exercise"], fault, codes) for codes in found]
    return report


def main(argv: list[str]) -> int:
    include_test = "--include-test" in argv
    args = [a for a in argv if not a.startswith("--")]
    folder = Path(args[0]) if args else ROOT / RECORDINGS
    splits = json.loads((ROOT / REGISTRY).read_text(encoding="utf-8"))
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    report = evaluate_folder(folder, config, splits, include_test)
    for name in report["held_back_test"]:
        print(f"{name}: frozen test set, held back")
    for name in report["without_scenario"]:
        print(f"{name}: no scenario in the context, not scored")
    reps = [(fault, codes) for _, fault, codes in report["reps"]]
    if not reps:
        print("no scored repetition")
        return 0
    print(f"{len(reps)} repetitions")
    for code, s in score_codes(reps).items():
        if s["tp"] + s["fn"] + s["fp"] == 0:
            continue
        precision = "n/a" if s["precision"] is None else f"{s['precision']:.0%}"
        if s["recall"] is None:
            recall = "n/a"
        else:
            low, high = wilson(s["tp"], s["tp"] + s["fn"])
            recall = f"{s['recall']:.0%} [{low:.0%} ; {high:.0%}]"
        print(
            f"{code:14s} TP {s['tp']:3d} FP {s['fp']:3d} FN {s['fn']:3d}  "
            f"precision {precision}  recall {recall}"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
