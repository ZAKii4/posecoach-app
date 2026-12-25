"""Per-repetition details of one real recording: tempo, paths, mobility (lots 1 and 3).

Run: PYTHONPATH=lab uv run python lab/eval/figure_rep_details.py data/recordings/REC.csv
Output: docs/figures/<recording name>_details.png (curves and bars only: no image of the person).
Every number on the figure is computed here from the recording; nothing is typed in by hand.
"""

import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

from posecoach.clean import Cleaner
from posecoach.core import load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.mobility import deepest
from posecoach.recording import read_recording
from posecoach.reps import RepCounter
from posecoach.tempo import rep_tempo
from posecoach.trajectory import rep_paths

ROOT = Path(__file__).resolve().parents[2]
FIGURES = ROOT / "docs" / "figures"
COLORS = {"descent": "#1f6fb4", "bottom": "#9aa5b1", "ascent": "#2a9d4a"}


def main(argv: list[str], out_dir: Path = FIGURES) -> int:
    if len(argv) != 1:
        print(__doc__, file=sys.stderr)
        return 2
    path = Path(argv[0])
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    frames, context = read_recording(path)
    exercise = context["exercise"]
    extractor, counter = FeatureExtractor(config["visibility_min"]), RepCounter(config)
    cleaner = Cleaner(config, context["exercise"])  # D1 guard + A1 filter, as in the app
    events = []
    for frame in frames:
        event = counter.update(extractor.process(cleaner.update(frame)), exercise)
        if event is not None and event.counted:
            events.append(event)
    if not events:
        print("no counted repetition", file=sys.stderr)
        return 1

    fig, (ax_t, ax_p, ax_m) = plt.subplots(1, 3, figsize=(13, 4.2))
    reps = list(range(1, len(events) + 1))

    # (a) Tempo: stacked phases.
    tempos = [rep_tempo(e, exercise, config) for e in events]
    bottom = [0.0] * len(events)
    for phase in ("descent", "bottom", "ascent"):
        values = [0.0 if t is None else getattr(t, f"{phase}_s") for t in tempos]
        label = {"descent": "descente", "bottom": "bas", "ascent": "remontée"}[phase]
        ax_t.bar(reps, values, bottom=bottom, color=COLORS[phase], label=label)
        bottom = [b + v for b, v in zip(bottom, values, strict=True)]
    for r, t in zip(reps, tempos, strict=True):
        if t is not None:
            ax_t.text(r, bottom[r - 1] + 0.03, f"{t.range_deg:.0f}°", ha="center", fontsize=8)
    ax_t.set_ylim(0, max(bottom) * 1.15)
    ax_t.set(xlabel="répétition", ylabel="durée (s)", title="(a) Tempo et amplitude", xticks=reps)
    ax_t.legend(fontsize=8, loc="lower right")

    # (b) Paths relative to the ankle centre, in torso lengths; height = -y (image y points down).
    for e in events:
        paths = rep_paths(e)
        for name, p, color in (
            ("épaules", paths.shoulder, "#c0392b"),
            ("hanches", paths.hip, "#1f6fb4"),
        ):
            if p is not None:
                ax_p.plot(
                    [x for x, _ in p.points],
                    [-y for _, y in p.points],
                    color=color,
                    alpha=0.6,
                    lw=1,
                    label=name if e is events[0] else None,
                )
    ax_p.set_aspect("equal", adjustable="datalim")
    ax_p.set(
        xlabel="horizontal (longueurs de tronc)",
        ylabel="hauteur (longueurs de tronc)",
        title="(b) Trajectoires, origine aux chevilles",
    )
    ax_p.legend(fontsize=8)

    # (c) Mobility at the deepest image of each repetition.
    mobility = [deepest(e.features) for e in events]
    width = 0.27
    for k, (field, label, color) in enumerate(
        (
            ("knee", "genou", "#1f6fb4"),
            ("shin", "tibia / verticale", "#2a9d4a"),
            ("trunk", "buste / verticale", "#c0392b"),
        )
    ):
        values = [
            float("nan") if m is None or getattr(m, field) is None else getattr(m, field)
            for m in mobility
        ]
        ax_m.bar([r + (k - 1) * width for r in reps], values, width, color=color, label=label)
    ax_m.set_ylim(0, max(v for m in mobility if m for v in (m.knee, m.shin, m.trunk) if v) * 1.4)
    ax_m.set(xlabel="répétition", ylabel="angle (°)", title="(c) Au point le plus bas", xticks=reps)
    ax_m.legend(fontsize=8, loc="upper center", ncol=3)

    fig.suptitle(f"{path.stem} : {len(events)} répétitions comptées", fontsize=10)
    fig.tight_layout()
    out = out_dir / f"{path.stem}_details.png"
    fig.savefig(out, dpi=150)
    print(f"{out.name}: {len(events)} reps")
    for r, t, m, e in zip(reps, tempos, mobility, events, strict=True):
        p = rep_paths(e)
        print(
            f"rep {r}: descent {t.descent_s:.2f} s, bottom {t.bottom_s:.2f} s,"
            f" ascent {t.ascent_s:.2f} s, range {t.range_deg:.0f}°,"
            f" shoulder ratio {p.shoulder.ratio:.2f}, hip ratio {p.hip.ratio:.2f},"
            f" knee {m.knee:.0f}°, shin {m.shin:.0f}°, trunk {m.trunk:.0f}°"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
