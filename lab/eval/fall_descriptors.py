"""A2: can a second descriptor remove URFD false alarms without missing falls? Cross-validated.

For each clip that reaches CONFIRMING, three descriptors of the fall episode:
- `peak_vy`: highest hip descent speed (torso lengths/s) from 0.5 s before the impact to
  0.5 s after lying is seen (a fall is uncontrolled: faster than lying down on purpose);
- `decel`: drop of that speed in the 0.3 s after the peak, per second (the floor stops a fall);
- `ellipse_deg`: orientation of the main axis of all visible points (inertia ellipse, PCA)
  in the 0.5 s after lying is seen, 0 = vertical, 90 = horizontal.
A rule adds one gate `descriptor >= threshold` to the detector. The threshold is chosen on
half of the clips (stratified) and evaluated on the other half, 200 random splits. Choice
criterion "safety first": the highest threshold that misses no extra training fall, so a
false alarm (cancelled with "Je vais bien") is preferred to a missed fall.

Run: PYTHONPATH=lab uv run python lab/eval/fall_descriptors.py
Output: docs/results/fall_descriptors.json and a table.
"""

import json
import math
import random
import statistics
import sys
from pathlib import Path

import numpy as np

from eval.diagnose_fall_errors import _pixels, read, signals
from eval.eval_fall import DATA, wilson
from posecoach.core import load_thresholds

ROOT = Path(__file__).resolve().parents[2]
DESCRIPTORS = ("peak_vy", "decel", "ellipse_deg")
SPLITS = 200


def ellipse_deg(points: list[tuple[float, float]]) -> float | None:
    """Main-axis orientation of a point cloud, 0 = vertical, 90 = horizontal (None if < 3)."""
    if len(points) < 3:
        return None
    pts = np.asarray(points, dtype=float)
    _, vectors = np.linalg.eigh(np.cov((pts - pts.mean(axis=0)).T))
    x, y = vectors[:, 1]
    return math.degrees(math.atan2(abs(x), abs(y)))


def episode(t: list[float], vy: list[float | None], state: list[int]) -> dict | None:
    """Peak descent speed and deceleration around the first CONFIRMING (None if never)."""
    confirm = next((i for i, s in enumerate(state) if s >= 2), None)
    if confirm is None:
        return None
    impact = next((i for i in range(confirm + 1) if state[i] == 1), confirm)
    window = [
        k
        for k in range(len(t))
        if t[impact] - 0.5 <= t[k] <= t[confirm] + 0.5 and vy[k] is not None
    ]
    peak = max(window, key=lambda k: vy[k])
    after = [vy[k] for k in range(len(t)) if t[peak] < t[k] <= t[peak] + 0.3 and vy[k] is not None]
    return {
        "confirm": confirm,
        "peak_vy": vy[peak],
        "decel": (vy[peak] - min(after)) / 0.3 if after else None,
    }


def describe_all(config: dict) -> list[dict]:
    """One row per URFD clip: label, detector outcome, descriptors (None when not measurable)."""
    rows = []
    for path in sorted(DATA.glob("*.csv")):
        s = signals(path, config)
        row = {"clip": path.stem, "fall": path.stem.startswith("fall"), "detected": False}
        row |= dict.fromkeys(DESCRIPTORS)
        e = episode(s["t"], s["vy"], s["state"])
        if e is not None:
            frames, _ = read(path)
            angles = [
                a
                for k in range(e["confirm"], min(len(frames), e["confirm"] + 15))
                if (a := ellipse_deg(list(_pixels(frames[k], config["visibility_min"]).values())))
                is not None
            ]
            row |= {
                "detected": True,
                "peak_vy": e["peak_vy"],
                "decel": e["decel"],
                "ellipse_deg": statistics.median(angles) if angles else None,
            }
        rows.append(row)
    return rows


def predict(row: dict, descriptor: str | None, threshold: float) -> bool:
    """Detector outcome with an optional extra gate; an unmeasurable descriptor keeps the alarm."""
    if not row["detected"] or descriptor is None:
        return row["detected"]
    value = row[descriptor]
    return value is None or value >= threshold


def choose(rows: list[dict], descriptor: str) -> float:
    """Highest threshold that keeps every detected training fall (safety first)."""
    kept = [
        r[descriptor] for r in rows if r["fall"] and r["detected"] and r[descriptor] is not None
    ]
    return min(kept) if kept else -math.inf


def split(rows: list[dict], rng: random.Random) -> tuple[list[dict], list[dict]]:
    """Stratified half-half split (falls and ADL halved separately)."""
    train, test = [], []
    for label in (True, False):
        group = [r for r in rows if r["fall"] is label]
        rng.shuffle(group)
        half = len(group) // 2
        train += group[:half]
        test += group[half:]
    return train, test


def rates(rows: list[dict], descriptor: str | None, threshold: float) -> tuple[int, int, int, int]:
    """(falls detected, falls, ADL without alarm, ADL)."""
    falls = [r for r in rows if r["fall"]]
    adls = [r for r in rows if not r["fall"]]
    return (
        sum(predict(r, descriptor, threshold) for r in falls),
        len(falls),
        sum(not predict(r, descriptor, threshold) for r in adls),
        len(adls),
    )


def cross_validate(rows: list[dict], descriptor: str | None, splits: int = SPLITS) -> dict:
    """Threshold chosen on one half, counted on the other; both halves in turn, many splits."""
    rng = random.Random(0)
    sens, spec, thresholds = [], [], []
    for _ in range(splits):
        a, b = split(rows, rng)
        tp = fn = tn = fp = 0
        for train, test in ((a, b), (b, a)):
            threshold = choose(train, descriptor) if descriptor else 0.0
            thresholds.append(threshold)
            d, f, n, m = rates(test, descriptor, threshold)
            tp, fn, tn, fp = tp + d, fn + f - d, tn + n, fp + m - n
        sens.append(tp / (tp + fn))
        spec.append(tn / (tn + fp))
    falls = sum(r["fall"] for r in rows)
    adls = len(rows) - falls
    s, p = statistics.mean(sens), statistics.mean(spec)
    return {
        "sensitivity": s,
        "sensitivity_ci95": wilson(round(s * falls), falls),
        "specificity": p,
        "specificity_ci95": wilson(round(p * adls), adls),
        "threshold_median": statistics.median(thresholds) if descriptor else None,
    }


def main() -> int:
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    rows = describe_all(config)
    if not rows:
        print("no data: run `make data` first", file=sys.stderr)
        return 1
    result = {"clips": rows, "rules": {}}
    for descriptor in (None, *DESCRIPTORS):
        r = cross_validate(rows, descriptor)
        result["rules"][descriptor or "baseline"] = r
        print(
            f"{descriptor or 'baseline':12s} sens {100 * r['sensitivity']:.1f} % "
            f"[{100 * r['sensitivity_ci95'][0]:.1f} ; {100 * r['sensitivity_ci95'][1]:.1f}]  "
            f"spec {100 * r['specificity']:.1f} % "
            f"[{100 * r['specificity_ci95'][0]:.1f} ; {100 * r['specificity_ci95'][1]:.1f}]  "
            f"threshold {r['threshold_median']}"
        )
    out = ROOT / "docs" / "results" / "fall_descriptors.json"
    out.write_text(json.dumps(result, indent=1, default=float) + "\n")
    print(f"{out.relative_to(ROOT)} written")
    return 0


if __name__ == "__main__":
    sys.exit(main())
