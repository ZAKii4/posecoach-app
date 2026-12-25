"""Per-image cost of the analysis chain, in milliseconds, on a recording.

Measures only OUR code (smoothing, features, counter, posture, fall detector) on the machine
that runs it. It says nothing about the iPhone and excludes the pose model (ML Kit, measured
by the Lab screen): the iPhone figures are to be measured with Instruments.

Run: PYTHONPATH=lab uv run python lab/eval/benchmark.py REC.csv
"""

import statistics
import sys
import time
from pathlib import Path

from posecoach.core import load_thresholds
from posecoach.fall import FallDetector
from posecoach.features import FeatureExtractor
from posecoach.form import FormChecker
from posecoach.recording import read_recording
from posecoach.reps import RepCounter
from posecoach.stabilizer import Stabilizer

ROOT = Path(__file__).resolve().parents[2]


def main(argv: list[str]) -> int:
    if len(argv) != 1:
        print(__doc__, file=sys.stderr)
        return 2
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    frames, context = read_recording(Path(argv[0]))
    stages = {
        "stabilizer": Stabilizer(config),
        "features": FeatureExtractor(config["visibility_min"]),
        "reps": RepCounter(config),
        "fall": FallDetector(config),
    }
    checker = FormChecker(config, context["view"])
    times: dict[str, list[float]] = {name: [] for name in (*stages, "form", "total")}
    for frame in frames:
        start = time.perf_counter()
        t0 = time.perf_counter()
        stages["stabilizer"].update(frame)
        times["stabilizer"].append(time.perf_counter() - t0)
        t0 = time.perf_counter()
        features = stages["features"].process(frame)
        times["features"].append(time.perf_counter() - t0)
        t0 = time.perf_counter()
        event = stages["reps"].update(features, context["exercise"])
        times["reps"].append(time.perf_counter() - t0)
        t0 = time.perf_counter()
        if event is not None:
            checker.check(list(event.features), context["exercise"])
        times["form"].append(time.perf_counter() - t0)
        t0 = time.perf_counter()
        stages["fall"].process(frame)
        times["fall"].append(time.perf_counter() - t0)
        times["total"].append(time.perf_counter() - start)
    print(f"{len(frames)} images, {Path(argv[0]).name} (Python, this machine, not the iPhone)")
    for name, values in times.items():
        ordered = sorted(values)
        p95 = ordered[int(0.95 * (len(ordered) - 1))]
        print(
            f"  {name:10s} median {1000 * statistics.median(values):7.3f} ms   "
            f"p95 {1000 * p95:7.3f} ms"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
