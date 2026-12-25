"""F3: repetition counting against the number of repetitions actually done.

The reference is `performed_reps` in the JSON when present (counted live by a second person,
written by `lab/data/apply_counts.py`), else `expected_reps` (announced in the Lab screen).
People of the frozen test set are held back unless `--include-test` is given: that flag is for
the final evaluation only, never for choosing a threshold.

Run: PYTHONPATH=lab uv run python lab/eval/eval_counting.py [FOLDER] [--include-test]
"""

import sys
from pathlib import Path
from typing import Any

from data.splits import RECORDINGS, REGISTRY, split_of
from eval.metrics import bootstrap_by_person, normalized_mae, off_by_one
from posecoach.clean import Cleaner
from posecoach.core import load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.recording import read_recording
from posecoach.reps import SHALLOW_ERROR, RepCounter

ROOT = Path(__file__).resolve().parents[2]


def count_reps(path: Path, config: dict[str, Any]) -> tuple[int, dict[str, Any]]:
    frames, context = read_recording(path)
    extractor = FeatureExtractor(config["visibility_min"])
    cleaner = Cleaner(config, context["exercise"])  # D1 guard + A1 filter, as in the app
    counter = RepCounter(config)
    for frame in frames:
        counter.update(extractor.process(cleaner.update(frame)), context["exercise"])
    return counter.count, context


def evaluate_folder(
    folder: Path, config: dict[str, Any], splits: dict[str, Any], include_test: bool = False
) -> dict[str, Any]:
    scored: list[dict[str, Any]] = []
    without_reference: list[str] = []
    held_back: list[str] = []
    shallow: list[str] = []
    for path in sorted(folder.glob("*.csv")):
        if not path.with_suffix(".json").exists():
            continue  # a sheet or another file, not a recording
        predicted, context = count_reps(path, config)
        source = "performed_reps" if context.get("performed_reps") is not None else "expected_reps"
        expected = context.get(source)
        if expected is None or expected <= 0:
            without_reference.append(path.name)
            continue
        fault = context.get("scripted_fault")
        if fault is not None and fault == SHALLOW_ERROR.get(context["exercise"]):
            # Not deep enough on purpose: the app must not count these; scored in posture.
            shallow.append(path.name)
            continue
        group = split_of(str(context["subject"]), splits)
        if group == "test" and not include_test:
            held_back.append(path.name)
            continue
        scored.append(
            {
                "file": path.name,
                "subject": context["subject"],
                "exercise": context["exercise"],
                "split": group or "unregistered",
                "predicted": predicted,
                "expected": expected,
                "reference": source,
            }
        )
    return {
        "scored": scored,
        "without_reference": without_reference,
        "held_back_test": held_back,
        "shallow_by_design": shallow,
    }


def summarize(scored: list[dict[str, Any]]) -> dict[str, Any]:
    pairs = [(row["predicted"], row["expected"]) for row in scored]
    by_person: dict[str, list[tuple[int, int]]] = {}
    for row in scored:
        by_person.setdefault(row["subject"], []).append((row["predicted"], row["expected"]))
    summary: dict[str, Any] = {
        "series": len(pairs),
        "people": len(by_person),
        "mae": normalized_mae(pairs),
        "obo": off_by_one(pairs),
    }
    if len(by_person) >= 2:  # one person gives no spread between people
        summary["mae_ci"] = bootstrap_by_person(by_person, normalized_mae)
        summary["obo_ci"] = bootstrap_by_person(by_person, off_by_one)
    return summary


def main(argv: list[str]) -> int:
    include_test = "--include-test" in argv
    args = [a for a in argv if not a.startswith("--")]
    folder = Path(args[0]) if args else ROOT / RECORDINGS
    import json

    splits = json.loads((ROOT / REGISTRY).read_text(encoding="utf-8"))
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    report = evaluate_folder(folder, config, splits, include_test)
    for row in report["scored"]:
        print(
            f"{row['file']}: counted {row['predicted']}, "
            f"announced {row['expected']} [{row['split']}]"
        )
    for name in report["without_reference"]:
        print(f"{name}: no announced count, not scored")
    for name in report["shallow_by_design"]:
        print(f"{name}: scripted shallow series, not counted on purpose (scored in posture)")
    for name in report["held_back_test"]:
        print(f"{name}: frozen test set, held back (use --include-test for the final run)")
    if report["scored"]:
        s = summarize(report["scored"])
        print(
            f"\n{s['series']} series, {s['people']} people: MAE {s['mae']:.3f} (target < 0.10), "
            f"OBO {s['obo']:.0%} (target > 80 %)"
        )
        if "mae_ci" in s:
            print(
                f"95 % bootstrap by person: MAE [{s['mae_ci'][0]:.3f} ; {s['mae_ci'][1]:.3f}], "
                f"OBO [{s['obo_ci'][0]:.0%} ; {s['obo_ci'][1]:.0%}]"
            )
        else:
            print("fewer than 2 people: no interval (the spread between people is unknown)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
