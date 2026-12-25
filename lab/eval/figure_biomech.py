"""A5 on a real recording: centre of mass, balance over the feet, composite score per rep.

Run: PYTHONPATH=lab uv run python lab/eval/figure_biomech.py data/recordings/REC.csv
Output: docs/figures/<recording>_biomech.png (curves only, no image of the person).
Same chain as the app session: filter, features, counter, posture rules, DTW regularity, score.
"""

import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

from posecoach.biomech import base_ratio, centre_of_mass, knee_difference
from posecoach.clean import Cleaner
from posecoach.core import load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.form import FormChecker
from posecoach.recording import read_recording
from posecoach.rep_quality import RepQualityMonitor
from posecoach.reps import RepCounter
from posecoach.score import rep_score
from posecoach.tempo import rep_tempo

ROOT = Path(__file__).resolve().parents[2]
FIGURES = ROOT / "docs" / "figures"
LABELS = {
    "amplitude": "amplitude",
    "posture": "posture",
    "control": "contrôle",
    "regularity": "régularité",
    "symmetry": "symétrie (face)",
    "total": "total",
}


def main(argv: list[str], out_dir: Path = FIGURES) -> int:
    if len(argv) != 1:
        print(__doc__, file=sys.stderr)
        return 2
    path = Path(argv[0])
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    frames, context = read_recording(path)
    exercise, view = context["exercise"], context["view"]
    cleaner = Cleaner(config, exercise)  # D1 guard + A1 filter, as in the app
    extractor, counter = FeatureExtractor(config["visibility_min"]), RepCounter(config)
    checker, quality = FormChecker(config, view), RepQualityMonitor(config)
    t0 = frames[0].t
    times, com_y, ratios, scores = [], [], [], []
    for frame in frames:
        f = cleaner.update(frame)
        features = extractor.process(f)
        com = centre_of_mass(f, config)
        times.append((frame.t - t0) / 1e6)
        torso = extractor.torso_length
        ankle = features.measures.get("ankle_y")  # torso lengths, y down
        com_y.append(None if com is None or not torso or ankle is None else ankle - com[1] / torso)
        ratios.append(None if com is None else base_ratio(f, com, config["visibility_min"]))
        event = counter.update(features, exercise)
        if event is None:
            continue
        errors = set(event.errors) | set(checker.check(list(event.features), exercise))
        tempo = rep_tempo(event, exercise, config)
        q = quality.update(event, exercise)
        diffs = [d for x in event.features if (d := knee_difference(x)) is not None]
        s = rep_score(
            config,
            exercise,
            None if tempo is None else tempo.min_angle,
            len(errors),
            None if tempo is None else tempo.descent_s,
            None if q is None else q.score,
            sum(diffs) / len(diffs) if diffs else None,
            view,
        )
        if event.counted:
            scores.append(s)

    known = [r for r in ratios if r is not None]
    print(f"{path.name}: centre of mass available on {len(known)}/{len(ratios)} images")
    if known:
        inside = sum(abs(r) <= 1 for r in known)
        print(
            f"  over the feet (|ratio| <= 1) on {inside}/{len(known)} images, "
            f"ratio from {min(known):+.2f} to {max(known):+.2f}"
        )
    for k, s in enumerate(scores, start=1):
        parts = ", ".join(f"{n} {'-' if v is None else round(v)}" for n, v in s.parts().items())
        print(f"  rep {k}: total {s.total:.0f} ({parts})")

    fig, (a, b, c) = plt.subplots(1, 3, figsize=(13, 3.8))
    a.plot(
        [t for t, y in zip(times, com_y, strict=True) if y is not None],
        [y for y in com_y if y is not None],
        color="#1f6fb4",
    )
    a.set(
        xlabel="temps (s)",
        ylabel="hauteur (longueurs de tronc)",
        title="(a) Centre de masse au-dessus des chevilles",
    )
    b.plot([t for t, r in zip(times, ratios, strict=True) if r is not None], known, color="#2a9d4a")
    b.axhspan(-1, 1, color="#2a9d4a", alpha=0.08, label="au-dessus des pieds")
    b.set(
        xlabel="temps (s)",
        ylabel="position (0 = milieu des pieds)",
        title="(b) Centre de masse au-dessus des pieds",
    )
    b.legend(fontsize=8)
    names = list(scores[0].parts()) if scores else []
    width = 0.8 / max(1, len(names) + 1)
    for k, name in enumerate([*names, "total"]):
        values = [s.total if name == "total" else s.parts()[name] for s in scores]
        c.bar(
            [i + 1 + (k - len(names) / 2) * width for i in range(len(scores))],
            [float("nan") if v is None else v for v in values],
            width,
            label=LABELS[name],
        )
    c.set(
        xlabel="répétition",
        ylabel="score (0-100)",
        title="(c) Score composite par répétition",
        ylim=(0, 115),
    )
    c.legend(fontsize=7, ncol=3, loc="upper center")
    fig.suptitle(f"{path.stem}", fontsize=10)
    fig.tight_layout()
    out = out_dir / f"{path.stem}_biomech.png"
    fig.savefig(out, dpi=150)
    print(f"{out.name} written")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
