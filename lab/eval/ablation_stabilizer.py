"""Ablation 2 on real recordings: raw skeleton against the Stabilizer (Kalman with R(v)).

Measured on the segments where the person stands still (first `REST_S` seconds, before the
first repetition): jitter = standard deviation of the knee angle. Then the effect on the
counted repetitions: count, bottom angle and timing shift. Nothing is tuned here.

Run: PYTHONPATH=lab uv run python lab/eval/ablation_stabilizer.py REC.csv [REC.csv ...]
"""

import statistics
import sys
from pathlib import Path

from posecoach.core import load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.recording import read_recording
from posecoach.reps import RepCounter, counting_angle
from posecoach.stabilizer import Stabilizer

ROOT = Path(__file__).resolve().parents[2]
REST_S = 1.2


def run(path: Path, config: dict, smooth: bool) -> dict:
    frames, context = read_recording(path)
    exercise = context["exercise"]
    stabilizer = Stabilizer(config)
    extractor, counter = FeatureExtractor(config["visibility_min"]), RepCounter(config)
    t0 = frames[0].t
    rest, bottoms, starts = [], [], []
    for frame in frames:
        features = extractor.process(stabilizer.update(frame) if smooth else frame)
        if (frame.t - t0) / 1e6 < REST_S and (angle := counting_angle(features, "knee")):
            rest.append(angle)
        event = counter.update(features, exercise)
        if event is not None and event.counted:
            angles = [a for f in event.features if (a := counting_angle(f, "knee")) is not None]
            bottoms.append(min(angles))
            starts.append((event.start_t - t0) / 1e6)
    return {
        "rest_std": statistics.pstdev(rest),
        "count": counter.count,
        "bottoms": bottoms,
        "starts": starts,
    }


def main(argv: list[str]) -> int:
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    for name in argv:
        path = Path(name)
        raw, smooth = run(path, config, False), run(path, config, True)
        print(f"\n{path.name}")
        print(
            f"  rest jitter (knee angle std): raw {raw['rest_std']:.2f} deg, "
            f"smoothed {smooth['rest_std']:.2f} deg"
        )
        print(f"  counted: raw {raw['count']}, smoothed {smooth['count']}")
        if raw["bottoms"] and len(raw["bottoms"]) == len(smooth["bottoms"]):
            shifts = [1000 * (b - a) for a, b in zip(raw["starts"], smooth["starts"], strict=True)]
            drops = [a - b for a, b in zip(raw["bottoms"], smooth["bottoms"], strict=True)]
            print(f"  rep start shift (ms): {[round(s) for s in shifts]}")
            print(f"  bottom angle raised by smoothing (deg): {[round(-d, 1) for d in drops]}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
