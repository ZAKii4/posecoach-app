"""Knee (or elbow) angle of one real recording, with the thresholds and the counted reps.

Run: PYTHONPATH=lab uv run python lab/eval/figure_recording.py data/recordings/REC.csv
Output: docs/figures/<recording name>_angle.png (a curve of angles: no image of the person).
"""

import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

from posecoach.clean import Cleaner
from posecoach.core import load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.recording import read_recording
from posecoach.reps import COUNTING_JOINT, RepCounter, counting_angle

ROOT = Path(__file__).resolve().parents[2]
FIGURES = ROOT / "docs" / "figures"


def main(argv: list[str], out_dir: Path = FIGURES) -> int:
    if len(argv) != 1:
        print(__doc__, file=sys.stderr)
        return 2
    path = Path(argv[0])
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    frames, context = read_recording(path)
    exercise = context["exercise"]
    joint = COUNTING_JOINT.get(exercise, "knee")
    extractor, counter = FeatureExtractor(config["visibility_min"]), RepCounter(config)
    cleaner = Cleaner(config, context["exercise"])  # D1 guard + A1 filter, as in the app
    t0 = frames[0].t
    times, angles, reps = [], [], []
    for frame in frames:
        features = extractor.process(cleaner.update(frame))
        times.append((frame.t - t0) / 1e6)
        angles.append(counting_angle(features, joint))
        event = counter.update(features, exercise)
        if event is not None:
            reps.append(((event.start_t - t0) / 1e6, (event.end_t - t0) / 1e6, event.counted))

    fig, ax = plt.subplots(figsize=(9, 3.6))
    ax.plot(
        [t for t, a in zip(times, angles, strict=True) if a is not None],
        [a for a in angles if a is not None],
        color="#1f6fb4",
        label=f"angle du {'coude' if joint == 'elbow' else 'genou'} (ML Kit)",
    )
    for start, end, counted in reps:
        ax.axvspan(start, end, color="#2a9d4a" if counted else "#c0392b", alpha=0.15)
    limits = config[exercise]
    ax.axhline(limits["angle_up"], color="grey", ls="--", lw=1, label="seuil haut")
    ax.axhline(limits["angle_down"], color="black", ls="--", lw=1, label="seuil bas")
    hidden = sum(a is None for a in angles)
    ax.set(
        xlabel="temps (s)",
        ylabel="angle (°)",
        title=f"{path.stem}\n{counter.count} répétitions comptées, "
        f"{hidden}/{len(angles)} images sans articulation visible",
    )
    ax.title.set_fontsize(10)
    ax.legend(loc="lower right", fontsize=8)
    fig.tight_layout()
    out = out_dir / f"{path.stem}_angle.png"
    fig.savefig(out, dpi=150)
    print(f"{out.name}: {counter.count} counted, {hidden} images without the joint")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
