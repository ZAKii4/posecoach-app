"""Final TEST of the fall detector on Le2i (decision M27): run once, after the freeze.

Le2i is never used to choose a threshold. Per clip, from the annotated fall frames:
- a fall is detected when CONFIRMING or ALERT is reached from `fall_le2i.pre_margin_s` before the
  annotated start to `post_margin_s` after its end;
- any CONFIRMING or ALERT earlier than that is a false alarm, counted per hour of the
  pre-fall footage (Le2i has only 3 clips without a fall: specificity alone is meaningless);
- the delay is from the annotated start to the first IMPACT.

Prerequisite: `PYTHONPATH=lab uv run python lab/extract/le2i.py extract`.
Run: PYTHONPATH=lab uv run python lab/eval/eval_fall_le2i.py
Output: docs/results/fall_le2i.json and a summary (sensitivity with Wilson 95 % interval).
"""

import json
import statistics
import sys
from pathlib import Path

from eval.eval_fall import wilson
from posecoach.core import load_thresholds
from posecoach.fall import FallDetector, FallState
from posecoach.recording import read_recording

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "data" / "external" / "le2i"
# `fall_le2i` in config/thresholds.json: the annotations mark the visible fall, and the descent
# may start a little before it (pre margin); lying is confirmed a little after (post margin).
MARGINS = {"pre_margin_s": 1.0, "post_margin_s": 3.0}  # test defaults only, the config wins
ALARM = (FallState.CONFIRMING, FallState.ALERT)


def clip_outcome(
    timeline: list[tuple[float, FallState]],
    fall: tuple[float, float] | None,
    margins: dict | None = None,
) -> dict:
    """Detection, false alarm and delay of one clip from its (seconds, state) timeline.

    `fall` is the annotated (start, end) in seconds, None for a clip without a fall.
    """
    if not timeline:
        return {"detected": False, "false_alarm": False, "delay_s": None, "pre_fall_s": 0.0}
    start = timeline[0][0]
    if fall is None:
        open_from = open_to = float("inf")
        pre_end = timeline[-1][0]
    else:
        m = margins or MARGINS
        open_from, open_to = fall[0] - m["pre_margin_s"], fall[1] + m["post_margin_s"]
        pre_end = min(open_from, timeline[-1][0])
    alarms = [t for t, s in timeline if s in ALARM]
    impacts = [t for t, s in timeline if s is FallState.IMPACT and t >= open_from]
    detected = fall is not None and any(open_from <= t <= open_to for t in alarms)
    return {
        "detected": detected,
        "false_alarm": any(t < open_from for t in alarms),
        "delay_s": impacts[0] - fall[0] if detected and impacts else None,
        "pre_fall_s": max(0.0, pre_end - start),
    }


def summarize(outcomes: dict[str, dict], falls: dict[str, bool]) -> dict:
    """Sensitivity (Wilson 95 %), false alarms per hour of pre-fall footage, median delay."""
    fall_clips = [k for k in outcomes if falls[k]]
    good = sum(outcomes[k]["detected"] for k in fall_clips)
    hours = sum(o["pre_fall_s"] for o in outcomes.values()) / 3600
    alarms = sum(o["false_alarm"] for o in outcomes.values())
    delays = [o["delay_s"] for o in outcomes.values() if o["delay_s"] is not None]
    return {
        "falls": len(fall_clips),
        "detected": good,
        "sensitivity": good / len(fall_clips) if fall_clips else None,
        "sensitivity_ci95": wilson(good, len(fall_clips)) if fall_clips else None,
        "missed": sorted(k for k in fall_clips if not outcomes[k]["detected"]),
        "false_alarms": alarms,
        "pre_fall_hours": hours,
        "false_alarms_per_hour": alarms / hours if hours else None,
        "median_delay_s": statistics.median(delays) if delays else None,
    }


def evaluate(data: Path, thresholds: dict) -> tuple[dict[str, dict], dict[str, bool]]:
    detector = FallDetector(thresholds)
    outcomes, falls = {}, {}
    for path in sorted(data.glob("*.csv")):
        if not path.with_suffix(".json").exists():
            continue
        frames, context = read_recording(path)
        window = context.get("fall_frames")
        if window is None or not frames:
            continue
        fps = context["fps"]
        fall = None if tuple(window) == (0, 0) else ((window[0] - 1) / fps, (window[1] - 1) / fps)
        detector.reset()
        timeline = [(frame.t / 1e6, detector.process(frame)) for frame in frames]
        outcomes[path.stem] = clip_outcome(timeline, fall, thresholds["fall_le2i"])
        falls[path.stem] = fall is not None
    return outcomes, falls


def main() -> int:
    outcomes, falls = evaluate(DATA, load_thresholds(ROOT / "config" / "thresholds.json"))
    if not outcomes:
        print("no data: run `lab/extract/le2i.py extract` first", file=sys.stderr)
        return 1
    s = summarize(outcomes, falls)
    low, high = s["sensitivity_ci95"] or (0, 0)
    print(
        f"sensitivity {s['detected']}/{s['falls']} = {100 * (s['sensitivity'] or 0):.1f} % "
        f"[{100 * low:.1f} ; {100 * high:.1f}]; false alarms {s['false_alarms']} in "
        f"{s['pre_fall_hours']:.2f} h before the falls; median delay {s['median_delay_s']} s"
    )
    out = ROOT / "docs" / "results" / "fall_le2i.json"
    out.write_text(json.dumps({"summary": s, "clips": outcomes}, indent=1) + "\n")
    print(f"{out.relative_to(ROOT)} written")
    return 0


if __name__ == "__main__":
    sys.exit(main())
