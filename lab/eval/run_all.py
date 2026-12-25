"""`make eval`: every available evaluation in one table, with the data it ran on.

Sections without data say so instead of being left out silently. Writes
`docs/results/results.json` and `docs/results/results.md` (same numbers, two formats).
The frozen test people are held back: the table is for development.

Run: PYTHONPATH=lab uv run python lab/eval/run_all.py
"""

import json
import subprocess
import sys
from pathlib import Path

from data.splits import RECORDINGS, REGISTRY
from eval.eval_counting import evaluate_folder
from eval.eval_counting import summarize as summarize_counting
from eval.eval_fall import DATA as URFD
from eval.eval_fall import evaluate
from eval.eval_fall import summarize as summarize_fall
from posecoach.core import load_thresholds

ROOT = Path(__file__).resolve().parents[2]


def commit() -> str:
    try:
        out = subprocess.run(
            ["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, capture_output=True, text=True
        )
        return out.stdout.strip() or "unknown"
    except OSError:
        return "unknown"


def collect() -> dict:
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    splits = json.loads((ROOT / REGISTRY).read_text(encoding="utf-8"))
    results: dict = {"commit": commit(), "thresholds_version": config["version"]}

    urfd = ROOT / URFD
    if any(urfd.glob("*.csv")):
        outcome = evaluate(urfd, config)
        results["fall_urfd"] = {
            **summarize_fall(outcome["detected"]),
            "alerts_reached": len(outcome["alert_delays_s"]),
            "source": "URFD (development set, thresholds were tuned on it: optimistic)",
        }
    else:
        results["fall_urfd"] = "no data: run `make data`"

    report = evaluate_folder(ROOT / RECORDINGS, config, splits)
    if report["scored"]:
        results["counting"] = {
            **summarize_counting(report["scored"]),
            "source": "home recordings with an announced count",
        }
    else:
        results["counting"] = "no recording with an announced count (expected_reps)"
    results["counting_unscored"] = report["without_reference"]
    return results


def markdown(results: dict) -> str:
    lines = [f"# Results (commit {results['commit']})", ""]
    fall = results["fall_urfd"]
    if isinstance(fall, dict):
        for key in ("sensitivity", "specificity"):
            s = fall[key]
            lines.append(
                f"- Fall, {key}: {s['good']}/{s['total']} = {100 * s['rate']:.1f} % "
                f"[{100 * s['ci95'][0]:.1f} ; {100 * s['ci95'][1]:.1f}]"
            )
        lines.append(f"- 5 s alert reached in {fall['alerts_reached']} falls ({fall['source']})")
    else:
        lines.append(f"- Fall: {fall}")
    counting = results["counting"]
    if isinstance(counting, dict):
        lines.append(
            f"- Counting: {counting['series']} series, {counting['people']} people, "
            f"MAE {counting['mae']:.3f}, OBO {counting['obo']:.0%}"
        )
    else:
        lines.append(f"- Counting: {counting}")
    if results["counting_unscored"]:
        lines.append(
            f"- Not scored (no announced count): {len(results['counting_unscored'])} files"
        )
    return "\n".join(lines) + "\n"


def main() -> int:
    results = collect()
    out = ROOT / "docs" / "results"
    out.mkdir(parents=True, exist_ok=True)
    (out / "results.json").write_text(json.dumps(results, indent=2) + "\n", encoding="utf-8")
    (out / "results.md").write_text(markdown(results), encoding="utf-8")
    print(markdown(results))
    return 0


if __name__ == "__main__":
    sys.exit(main())
