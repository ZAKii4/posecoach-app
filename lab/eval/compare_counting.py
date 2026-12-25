"""A4: hysteresis automaton against valley detection and autocorrelation, same input series.

Synthetic knee-angle series at 25 images/s with a known count, seven situations: clean, strong
noise, aberrant images, pauses, partial squats (not to be counted), changing tempo, missing
images. The baselines are tuned on TUNE_SEEDS (own grid, criterion: mean normalized MAE over
all situations); everything is reported on REPORT_SEEDS. The automaton keeps the app thresholds
(nothing is tuned here). Then the real recordings, through the app pipeline (filter included).

Run: PYTHONPATH=lab uv run python lab/eval/compare_counting.py
Output: docs/figures/counting_methods.png and docs/results/counting_methods.json.
"""

import json
import math
import random
import statistics
import sys
from collections.abc import Callable
from pathlib import Path
from typing import Any

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

from eval.counting_baselines import count_autocorr, count_peaks
from posecoach.core import load_thresholds
from posecoach.features import FeatureExtractor, Features
from posecoach.recording import read_recording
from posecoach.reps import RepCounter, counting_angle
from posecoach.stabilizer import Stabilizer

ROOT = Path(__file__).resolve().parents[2]
FPS, REPS = 25, 8
TUNE_SEEDS, REPORT_SEEDS = range(10), range(100, 150)
Series = tuple[list[float | None], int]


def _cycle(rng: random.Random, period_s: float, low: float) -> list[float]:
    n = int(period_s * FPS)
    return [175 - (175 - low) * (1 - math.cos(2 * math.pi * i / n)) / 2 for i in range(n)]


def _rest(seconds: float) -> list[float]:
    return [175.0] * int(seconds * FPS)


def _noisy(values: list[float], rng: random.Random, sigma: float) -> list[float | None]:
    return [v + rng.gauss(0, sigma) for v in values]


def clean(rng: random.Random) -> Series:
    v = _rest(1)
    for _ in range(REPS):
        v += _cycle(rng, 2.0, rng.uniform(80, 95))
    return _noisy(v + _rest(1), rng, 2.0), REPS


def strong_noise(rng: random.Random) -> Series:
    v, n = clean(rng)
    return [x + rng.gauss(0, 6.0) for x in v if x is not None], n


def aberrant(rng: random.Random) -> Series:
    v, n = clean(rng)
    return [rng.uniform(40, 180) if rng.random() < 0.03 else x for x in v], n


def pauses(rng: random.Random) -> Series:
    v = _rest(1)
    for _ in range(REPS):
        v += _cycle(rng, 2.0, rng.uniform(80, 95)) + _rest(rng.uniform(0.5, 4.0))
    return _noisy(v, rng, 2.0), REPS


def partial(rng: random.Random) -> Series:
    v = _rest(1)
    kinds = [True] * REPS + [False] * 4
    rng.shuffle(kinds)
    for full in kinds:
        v += _cycle(rng, 2.0, rng.uniform(80, 95) if full else rng.uniform(125, 140))
    return _noisy(v + _rest(1), rng, 2.0), REPS


def tempo(rng: random.Random) -> Series:
    v = _rest(1)
    for _ in range(REPS):
        v += _cycle(rng, rng.uniform(1.0, 3.5), rng.uniform(80, 95))
    return _noisy(v + _rest(1), rng, 2.0), REPS


def missing(rng: random.Random) -> Series:
    v, n = clean(rng)
    return [None if rng.random() < 0.10 else x for x in v], n


SITUATIONS: dict[str, Callable[[random.Random], Series]] = {
    "propre": clean,
    "bruit 6°": strong_noise,
    "aberrations 3 %": aberrant,
    "pauses": pauses,
    "partiels": partial,
    "tempo variable": tempo,
    "10 % manquants": missing,
}


def automaton(values: list[float | None], config: dict) -> int:
    counter = RepCounter(config)
    for i, v in enumerate(values):
        angles = {} if v is None else {"knee_l": v, "knee_r": v}
        counter.update(Features(int(i * 1_000_000 / FPS), angles, {}, {}), "squat")
    return counter.count


def methods(config: dict) -> dict[str, Callable[[list[float | None], list[float]], int]]:
    b = config["counting_baselines"]
    return {
        "automate": lambda v, t: automaton(v, config),
        "pics": lambda v, t: count_peaks(v, t, b["prominence_deg"], b["min_distance_s"]),
        "autocorrélation": lambda v, t: count_autocorr(
            v, t, b["min_period_s"], b["max_period_s"], b["min_amplitude_deg"]
        ),
    }


def score(method: Callable, seeds: range) -> dict[str, dict[str, float]]:
    out = {}
    for name, make in SITUATIONS.items():
        errors, exact = [], 0
        for seed in seeds:
            values, truth = make(random.Random(f"{name}-{seed}"))
            times = [i / FPS for i in range(len(values))]
            got = method(values, times)
            errors.append(abs(got - truth) / truth)
            exact += got == truth
        out[name] = {"mae": statistics.mean(errors), "exact": exact / len(seeds)}
    return out


def tune(config: dict) -> dict[str, Any]:
    """Own grid for each baseline; criterion: mean normalized MAE over the situations."""
    b = dict(config["counting_baselines"])

    def mean_mae(method: Callable) -> float:
        return statistics.mean(r["mae"] for r in score(method, TUNE_SEEDS).values())

    peaks = min(
        (
            (p, d)
            for p in (20, 30, 40, 50, 60, 70, 75, 80, 85, 90)
            for d in (0.3, 0.5, 0.8, 1.2, 1.6, 2.0)
        ),
        key=lambda pd: mean_mae(lambda v, t: count_peaks(v, t, pd[0], pd[1])),
    )
    amplitude = min(
        (5, 10, 20, 30, 40, 50, 60),
        # Ties: the largest amplitude (the most careful against a person standing still).
        key=lambda a: (
            mean_mae(lambda v, t: count_autocorr(v, t, b["min_period_s"], b["max_period_s"], a)),
            -a,
        ),
    )
    return {"prominence_deg": peaks[0], "min_distance_s": peaks[1], "min_amplitude_deg": amplitude}


def real(config: dict) -> dict[str, dict[str, int]]:
    out = {}
    for path in sorted((ROOT / "data" / "recordings").glob("rec_*.csv")):
        frames, context = read_recording(path)
        stabilizer, extractor = Stabilizer(config), FeatureExtractor(config["visibility_min"])
        smooth = stabilizer.applies_to(context["exercise"])
        values = [
            counting_angle(extractor.process(stabilizer.update(f) if smooth else f), "knee")
            for f in frames
        ]
        times = [(f.t - frames[0].t) / 1e6 for f in frames]
        counts = {}
        for name, method in methods(config).items():
            if name == "automate":  # the app counter, fed exactly like the app
                counter, ex2, st2 = (
                    RepCounter(config),
                    FeatureExtractor(config["visibility_min"]),
                    Stabilizer(config),
                )
                for f in frames:
                    counter.update(ex2.process(st2.update(f) if smooth else f), context["exercise"])
                counts[name] = counter.count
            else:
                counts[name] = method(values, times)
        out[path.stem] = counts
    return out


def main() -> int:
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    tuned = tune(config)
    print(f"baselines tuned on seeds {list(TUNE_SEEDS)}: {tuned}")
    print(f"config values used for the report: {config['counting_baselines']}")
    results = {name: score(m, REPORT_SEEDS) for name, m in methods(config).items()}
    names = list(SITUATIONS)
    print(f"\nnormalized MAE / exact count, {len(REPORT_SEEDS)} seeds per situation (truth {REPS})")
    print(f"{'situation':16s}" + "".join(f"{m:>26s}" for m in results))
    for s in names:
        print(
            f"{s:16s}"
            + "".join(f"{r[s]['mae']:>15.3f} / {r[s]['exact']:>6.0%}" for r in results.values())
        )
    means = {m: statistics.mean(r[s]["mae"] for s in names) for m, r in results.items()}
    print(f"{'moyenne':16s}" + "".join(f"{v:>26.3f}" for v in means.values()))
    on_real = real(config)
    for rec, counts in on_real.items():
        print(f"{rec}: {counts}")

    (ROOT / "docs" / "results" / "counting_methods.json").write_text(
        json.dumps(
            {
                "tuned_on_tune_seeds": tuned,
                "config": config["counting_baselines"],
                "report_seeds": [REPORT_SEEDS.start, REPORT_SEEDS.stop],
                "synthetic": results,
                "mean_mae": means,
                "real": on_real,
            },
            indent=2,
            ensure_ascii=False,
        )
        + "\n"
    )
    fig, ax = plt.subplots(figsize=(11, 4.2))
    width = 0.27
    colors = {"automate": "#1f6fb4", "pics": "#e0a030", "autocorrélation": "#c0392b"}
    for k, (m, r) in enumerate(results.items()):
        ax.bar(
            [i + (k - 1) * width for i in range(len(names))],
            [r[s]["mae"] for s in names],
            width,
            color=colors[m],
            label=f"{m} (moyenne {means[m]:.3f})",
        )
    ax.axhline(0.10, color="grey", ls="--", lw=1, label="cible MAE < 0,10")
    ax.set_xticks(range(len(names)), names)
    ax.set(
        ylabel="MAE normalisée (plus bas = mieux)",
        title=f"Comptage : automate contre méthodes classiques ({len(REPORT_SEEDS)} tirages "
        "par situation, non utilisés au réglage)",
    )
    ax.legend(fontsize=8)
    fig.tight_layout()
    out = ROOT / "docs" / "figures" / "counting_methods.png"
    fig.savefig(out, dpi=150)
    print(f"{out.relative_to(ROOT)} written")
    return 0


if __name__ == "__main__":
    sys.exit(main())
