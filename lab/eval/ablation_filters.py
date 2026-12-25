"""A1: ablation of the pose filters (raw, moving average, Kalman, One Euro).

1. Synthetic profile skeleton with a KNOWN knee angle: 3 s at rest, 4 squats of 2 s, 4 fast
   squats of 1 s. White noise of NOISE (normalized units, measured on the 19/12 recording at rest:
   0.003 to 0.004) on every coordinate.
2. Fair tuning: every filter gets its own grid; the same criterion (RMSE of the knee angle over
   the whole signal) is minimized on TUNE_SEEDS. The reported synthetic numbers use other seeds.
3. The tuned filters run on the real recordings (no truth there): jitter at rest, number of
   repetitions, shift against the raw angle (cross-correlation), bottom angle.

Run: PYTHONPATH=lab uv run python lab/eval/ablation_filters.py [REC.csv ...]
Output: docs/figures/ablation_filters.png and docs/results/ablation_filters.json.
"""

import json
import math
import random
import statistics
import sys
from pathlib import Path
from typing import Any

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from eval.rehearsal import HEIGHT, WIDTH, figure
from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.recording import read_recording
from posecoach.reps import RepCounter, counting_angle
from posecoach.stabilizer import Stabilizer

ROOT = Path(__file__).resolve().parents[2]
FPS, NOISE = 25, 0.0035
TUNE_SEEDS, REPORT_SEEDS = range(5), range(100, 120)
MAX_LAG_MS = 20.0  # half an image at 25 images/s
REST_S, NORMAL_S, FAST_S, REPS = 3.0, 2.0, 1.0, 4
GRIDS: dict[str, list[dict[str, Any]]] = {
    "none": [{}],
    "moving_average": [{"moving_average": {"window": w}} for w in (1, 2, 3, 4, 5, 7)],
    "kalman": [
        {"kalman": {"process_noise": q, "measurement_noise": NOISE**2}}
        for q in (0.01, 0.03, 0.1, 0.3, 1.0, 3.0, 10.0)
    ],
    "one_euro": [
        {"one_euro": {"min_cutoff": fc, "beta": b, "d_cutoff": 1.0}}
        for fc in (0.3, 0.6, 1.0, 1.5, 2.5, 4.0, 6.0, 10.0)
        for b in (0.0, 1.0, 3.0, 10.0, 30.0, 100.0, 300.0, 1000.0)
    ],
}
LABELS = {"none": "brut", "moving_average": "moyenne", "kalman": "Kalman", "one_euro": "One Euro"}
COLORS = {
    "none": "#9aa5b1",
    "moving_average": "#e0a030",
    "kalman": "#c0392b",
    "one_euro": "#1f6fb4",
}


def truth_angles() -> list[float]:
    """Knee angle at each image: rest, normal squats, fast squats (175 deg to 85 deg)."""
    angles = [175.0] * int(REST_S * FPS)
    for period in [NORMAL_S] * REPS + [FAST_S] * REPS:
        n = int(period * FPS)
        angles += [175 - 90 * (1 - math.cos(2 * math.pi * i / n)) / 2 for i in range(n)]
    return angles + [175.0] * FPS


def synthetic_frames(angles: list[float], seed: int) -> list[PoseFrame]:
    rng = random.Random(seed)
    frames = []
    for i, angle in enumerate(angles):
        points = figure(angle, 0.0)
        landmarks = []
        for index in range(33):
            if index not in points:
                landmarks.append(Landmark(0.0, 0.0, 0.0, 0.0))
                continue
            x, y = points[index]
            landmarks.append(
                Landmark(
                    x / WIDTH + rng.gauss(0, NOISE), y / HEIGHT + rng.gauss(0, NOISE), 0.0, 0.95
                )
            )
        frames.append(PoseFrame(i * 1_000_000 // FPS, tuple(landmarks), WIDTH, HEIGHT))
    return frames


def configured(base: dict, method: str, params: dict) -> dict:
    config = json.loads(json.dumps(base))
    config["stabilizer"]["method"] = method
    for section, values in params.items():
        config[section].update(values)
    return config


def knee_series(frames: list[PoseFrame], config: dict) -> tuple[list[float | None], int, list]:
    """Knee angle after filtering, the number of counted squats and their events."""
    stabilizer = Stabilizer(config)
    extractor, counter = FeatureExtractor(config["visibility_min"]), RepCounter(config)
    angles, events = [], []
    for frame in frames:
        features = extractor.process(stabilizer.update(frame))
        angles.append(counting_angle(features, "knee"))
        event = counter.update(features, "squat")
        if event is not None and event.counted:
            events.append(event)
    return angles, counter.count, events


def shift_ms(series: list[float | None], reference: list[float | None], max_lag: int = 12) -> float:
    """Delay of `series` behind `reference` (ms), below one image.

    The squared error is computed for whole-image shifts -max_lag..max_lag; a parabola through
    the best shift and its two neighbours gives the sub-image minimum.
    """
    a = np.array([np.nan if v is None else v for v in series])
    b = np.array([np.nan if v is None else v for v in reference])

    def err(s: int) -> float:
        diff = a[s:] - b[: len(b) - s] if s >= 0 else a[: len(a) + s] - b[-s:]
        return float(np.nanmean(diff**2))

    errors = {s: err(s) for s in range(-max_lag, max_lag + 1)}
    best = min(errors, key=errors.__getitem__)
    offset = 0.0
    if -max_lag < best < max_lag:
        left, mid, right = errors[best - 1], errors[best], errors[best + 1]
        curvature = left - 2 * mid + right
        if curvature > 0:
            offset = 0.5 * (left - right) / curvature
    return 1000 * (best + offset) / FPS


def synthetic_scores(config: dict, seeds: range) -> dict[str, float]:
    truth = truth_angles()
    rest = slice(FPS, int(REST_S * FPS))
    fast_start = int((REST_S + REPS * NORMAL_S) * FPS)
    fast = slice(fast_start, fast_start + int(REPS * FAST_S * FPS))
    rmse, jitter, lag_fast, counts, bottom = [], [], [], [], []
    for seed in seeds:
        angles, count, _ = knee_series(synthetic_frames(truth, seed), config)
        out = np.array([np.nan if v is None else v for v in angles])
        rmse.append(float(np.sqrt(np.nanmean((out - np.array(truth)) ** 2))))
        jitter.append(float(np.nanstd(out[rest])))
        lag_fast.append(shift_ms(list(out[fast]), truth[fast]))
        counts.append(count)
        lows = [np.nanmin(out[i : i + int(p * FPS)]) for i, p in _rep_starts()]
        bottom.append(float(np.mean(np.array(lows) - 85.0)))
    return {
        "rmse_deg": statistics.mean(rmse),
        "rest_jitter_deg": statistics.mean(jitter),
        "fast_lag_ms": statistics.mean(lag_fast),
        "count_mean": statistics.mean(counts),
        "count_expected": 2 * REPS,
        "bottom_bias_deg": statistics.mean(bottom),
    }


def _rep_starts() -> list[tuple[int, float]]:
    starts, i = [], int(REST_S * FPS)
    for period in [NORMAL_S] * REPS + [FAST_S] * REPS:
        starts.append((i, period))
        i += int(period * FPS)
    return starts


CRITERIA = {
    "rmse": "plus petite RMSE de l'angle du genou",
    "smooth": f"plus petit tremblement au repos, retard rapide <= {MAX_LAG_MS:.0f} ms (Casiez)",
}


def tune(base: dict) -> dict[str, dict[str, dict]]:
    """Best parameters of each method on TUNE_SEEDS, for each criterion of CRITERIA."""
    best: dict[str, dict[str, dict]] = {c: {} for c in CRITERIA}
    for method, grid in GRIDS.items():
        scores = [synthetic_scores(configured(base, method, p), TUNE_SEEDS) for p in grid]
        best["rmse"][method] = grid[min(range(len(grid)), key=lambda k: scores[k]["rmse_deg"])]
        allowed = [k for k in range(len(grid)) if scores[k]["fast_lag_ms"] <= MAX_LAG_MS]
        best["smooth"][method] = grid[min(allowed, key=lambda k: scores[k]["rest_jitter_deg"])]
    return best


def real_scores(path: Path, config: dict, raw: list[float | None]) -> dict[str, Any]:
    frames, _ = read_recording(path)
    angles, count, events = knee_series(frames, config)
    t0 = frames[0].t
    rest = [
        a for f, a in zip(frames, angles, strict=True) if a is not None and (f.t - t0) / 1e6 < 1.2
    ]
    bottoms = [
        min(a for f in e.features if (a := counting_angle(f, "knee")) is not None) for e in events
    ]
    return {
        "rest_jitter_deg": statistics.pstdev(rest),
        "count": count,
        "shift_vs_raw_ms": shift_ms(angles, raw),
        "bottoms_deg": [round(b, 1) for b in bottoms],
        "angles": angles,
    }


def main(argv: list[str]) -> int:
    base = load_thresholds(ROOT / "config" / "thresholds.json")
    recordings = [Path(a) for a in argv] or sorted((ROOT / "data" / "recordings").glob("rec_*.csv"))
    tuned = tune(base)
    results: dict[str, dict] = {}
    for criterion, best in tuned.items():
        configs = {m: configured(base, m, p) for m, p in best.items()}
        synthetic = {m: synthetic_scores(c, REPORT_SEEDS) for m, c in configs.items()}
        real: dict[str, dict] = {}
        for path in recordings:
            frames, _ = read_recording(path)
            raw, _, _ = knee_series(frames, configs["none"])
            real[path.stem] = {m: real_scores(path, c, raw) for m, c in configs.items()}
        results[criterion] = {
            "best": best,
            "configs": configs,
            "synthetic": synthetic,
            "real": real,
        }

        print(f"\n== criterion: {CRITERIA[criterion]}")
        print(f"tuned on seeds {list(TUNE_SEEDS)}, reported on {len(REPORT_SEEDS)} other seeds")
        print(
            f"{'filter':10s} {'params':58s} {'RMSE':>6s} {'jitter':>7s} {'lag':>6s} "
            f"{'count':>6s} {'bottom':>7s}"
        )
        for m in GRIDS:
            sc = synthetic[m]
            print(
                f"{LABELS[m]:10s} {json.dumps(best[m]):58s} {sc['rmse_deg']:6.2f} "
                f"{sc['rest_jitter_deg']:7.2f} {sc['fast_lag_ms']:6.0f} "
                f"{sc['count_mean']:4.1f}/{sc['count_expected']} {sc['bottom_bias_deg']:+7.2f}"
            )
        for name, by_method in real.items():
            print(f"  {name}")
            for m, r in by_method.items():
                print(
                    f"    {LABELS[m]:10s} jitter {r['rest_jitter_deg']:.2f} deg, "
                    f"count {r['count']}, "
                    f"shift {r['shift_vs_raw_ms']:.0f} ms, bottoms {r['bottoms_deg']}"
                )
    # Panels (a), (c), (d) show the retained operating point (Casiez criterion).
    configs, real = results["smooth"]["configs"], results["smooth"]["real"]

    out_json = ROOT / "docs" / "results" / "ablation_filters.json"
    out_json.write_text(
        json.dumps(
            {
                "noise": NOISE,
                "tune_seeds": list(TUNE_SEEDS),
                "report_seeds": [REPORT_SEEDS.start, REPORT_SEEDS.stop],
                "max_lag_ms": MAX_LAG_MS,
                "criteria": {
                    c: {
                        "description": CRITERIA[c],
                        "tuned_params": r["best"],
                        "synthetic": r["synthetic"],
                        "real": {
                            n: {
                                m: {k: v for k, v in x.items() if k != "angles"}
                                for m, x in d.items()
                            }
                            for n, d in r["real"].items()
                        },
                    }
                    for c, r in results.items()
                },
            },
            indent=2,
        )
        + "\n"
    )

    fig, axes = plt.subplots(2, 2, figsize=(13, 8))
    truth = truth_angles()
    frames = synthetic_frames(truth, REPORT_SEEDS[0])
    t = np.arange(len(truth)) / FPS
    ax = axes[0, 0]
    ax.plot(t, truth, "k--", lw=1, label="vérité")
    for m, c in configs.items():
        ax.plot(t, knee_series(frames, c)[0], color=COLORS[m], lw=1, label=LABELS[m])
    ax.set_xlim(REST_S + REPS * NORMAL_S - 0.2, REST_S + REPS * (NORMAL_S + FAST_S))
    ax.set(
        xlabel="temps (s)",
        ylabel="angle du genou (°)",
        title="(a) Synthétique, réglage retenu : squats rapides (1 s)",
    )
    ax.legend(fontsize=8, ncol=5, loc="lower center")

    ax = axes[0, 1]
    for criterion, marker in (("rmse", "o"), ("smooth", "s")):
        for m in GRIDS:
            sc = results[criterion]["synthetic"][m]
            ax.scatter(
                sc["fast_lag_ms"],
                sc["rest_jitter_deg"],
                s=80,
                marker=marker,
                color=COLORS[m],
                label=f"{LABELS[m]} ({'RMSE' if criterion == 'rmse' else 'lisse'})",
            )
    ax.axvline(MAX_LAG_MS, color="grey", ls=":", lw=1)
    ax.set(
        xlabel="retard en mouvement rapide (ms)",
        ylabel="tremblement au repos (°)",
        title=f"(b) Synthétique : compromis ({len(REPORT_SEEDS)} tirages non utilisés au réglage)",
    )
    ax.legend(fontsize=8)

    if real:
        name = max(real, key=lambda n: real[n]["none"]["count"])
        frames, _ = read_recording(next(p for p in recordings if p.stem == name))
        t = np.array([(f.t - frames[0].t) / 1e6 for f in frames])
        ax = axes[1, 0]
        for m in GRIDS:
            ax.plot(t, real[name][m]["angles"], color=COLORS[m], lw=1, label=LABELS[m])
        ax.set(
            xlabel="temps (s)",
            ylabel="angle du genou (°)",
            title=f"(c) Réel, réglage retenu (lisse) : {name}",
        )
        ax.legend(fontsize=8, ncol=4)

        ax = axes[1, 1]
        names = list(real)
        width = 0.2
        for k, m in enumerate(GRIDS):
            ax.bar(
                [i + (k - 1.5) * width for i in range(len(names))],
                [real[n][m]["rest_jitter_deg"] for n in names],
                width,
                color=COLORS[m],
                label=LABELS[m],
            )
        ax.set_xticks(
            range(len(names)),
            [n.replace("rec_", "").replace("_mlkit", "") for n in names],
            fontsize=8,
        )
        ax.set(
            ylabel="tremblement au repos (°)",
            title="(d) Réel, réglage retenu : tremblement au repos (1,2 s)",
        )
        ax.legend(fontsize=8)
    fig.tight_layout()
    out = ROOT / "docs" / "figures" / "ablation_filters.png"
    fig.savefig(out, dpi=150)
    print(f"\n{out.relative_to(ROOT)} and {out_json.relative_to(ROOT)} written")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
