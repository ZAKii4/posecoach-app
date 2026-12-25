"""Fall detector on URFD (after `make data`): sensitivity and specificity.

A sequence counts as detected when the detector reaches `confirming`: the URFD clips end
too soon after the fall for the 5 s confirmation. URFD is used for tuning, so these
figures are optimistic.

Usage: PYTHONPATH=lab uv run python lab/eval/eval_fall.py
"""

import math
import statistics
import sys
from pathlib import Path

from posecoach.core import load_thresholds
from posecoach.fall import FallDetector, FallState
from posecoach.recording import read_recording

DATA = Path("data/external/urfd")


def wilson(successes: int, total: int, z: float = 1.96) -> tuple[float, float]:
    """95 % confidence interval of a proportion."""
    p = successes / total
    centre = p + z * z / (2 * total)
    spread = z * math.sqrt(p * (1 - p) / total + z * z / (4 * total * total))
    scale = 1 + z * z / total
    # With no success the lower bound is exactly 0, with only successes the upper one exactly 1:
    # rounding must not leave 1e-17 on the wrong side of the rate.
    low = 0.0 if successes == 0 else max(0.0, (centre - spread) / scale)
    high = 1.0 if successes == total else min(1.0, (centre + spread) / scale)
    return low, high


def evaluate(data: Path, thresholds: dict) -> dict:
    """Per-video outcome on URFD: reached CONFIRMING or ALERT, and the delay to the alert."""
    detector = FallDetector(thresholds)
    detected: dict[str, list[tuple[str, bool]]] = {"fall": [], "adl": []}
    delays: list[float] = []
    for path in sorted(data.glob("*.csv")):
        frames, _ = read_recording(path)
        detector.reset()
        impact_t = alert_t = None
        states = set()
        for frame in frames:
            state = detector.process(frame)
            states.add(state)
            if state is FallState.IMPACT and impact_t is None:
                impact_t = frame.t
            if state is FallState.ALERT and alert_t is None:
                alert_t = frame.t
        kind = path.stem.split("-")[0]
        detected[kind].append((path.stem, bool(states & {FallState.CONFIRMING, FallState.ALERT})))
        if kind == "fall" and impact_t is not None and alert_t is not None:
            delays.append((alert_t - impact_t) / 1e6)
    return {"detected": detected, "alert_delays_s": delays}


def summarize(detected: dict[str, list[tuple[str, bool]]]) -> dict:
    out = {}
    for label, kind, wanted in (("sensitivity", "fall", True), ("specificity", "adl", False)):
        results = detected[kind]
        good = sum(positive is wanted for _, positive in results)
        low, high = wilson(good, len(results))
        out[label] = {
            "good": good,
            "total": len(results),
            "rate": good / len(results),
            "ci95": [low, high],
            "errors": [name for name, positive in results if positive is not wanted],
        }
    return out


def main() -> int:
    result = evaluate(DATA, load_thresholds(Path("config/thresholds.json")))
    if not all(result["detected"].values()):
        print("no data: run `make data` first", file=sys.stderr)
        return 1
    for label, s in summarize(result["detected"]).items():
        print(
            f"{label}: {s['good']}/{s['total']} = {100 * s['rate']:.1f} % "
            f"[{100 * s['ci95'][0]:.1f} ; {100 * s['ci95'][1]:.1f}]  "
            f"errors: {', '.join(s['errors']) or 'none'}"
        )
    delays = result["alert_delays_s"]
    falls = len(result["detected"]["fall"])
    print(f"alert (5 s of stillness) reached in {len(delays)}/{falls} falls", end="")
    print(f", median delay {statistics.median(delays):.1f} s" if delays else " (clips too short)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
