"""D5: tempo and depth of the bilan, live filters against an offline smoother without lag.

1. Same synthetic series as D4 (profile skeleton with iPhone-like pixel noise, 8 squats, a
   still pause at the bottom, jittered timestamps). The true tempo of each repetition is the
   tempo module (`tempo_of_samples`) applied to the noise-free angle at the same timestamps.
2. Angle series compared on the counted repetitions:
   - raw angle; One Euro (the app's live chain);
   - Kalman, forward pass only (a live filter), on the raw angle;
   - Rauch-Tung-Striebel (forward + backward), on the raw angle, i.e. what the bilan could do
     once the repetition is over.
   Measures: absolute error of descent, bottom pause and ascent durations (s) and of the
   lowest angle (deg).
3. q and r of Kalman / RTS are tuned on TUNE seeds (smallest mean phase error); REPORT seeds
   are distinct. 4. The real recording of s01: tempo per repetition and estimator (no truth).

Run: PYTHONPATH=lab uv run python lab/eval/ablation_rts.py
Output: docs/results/ablation_rts.json, docs/figures/ablation_rts.png
"""

import json
import random
import sys
from pathlib import Path
from typing import Any

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from eval.ablation_filters import synthetic_frames
from eval.ablation_velocity import REPS, jitter, truth
from posecoach.clean import Cleaner
from posecoach.core import PoseFrame, load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.recording import read_recording
from posecoach.reps import COUNTING_JOINT, RepCounter, counting_angle
from posecoach.rts import kalman_filter, rts_smooth
from posecoach.tempo import RepTempo, tempo_of_samples

ROOT = Path(__file__).resolve().parents[2]
TUNE, REPORT = range(0, 15), range(500, 560)
Q_GRID = (100.0, 300.0, 1000.0, 3000.0, 10000.0, 30000.0, 100000.0)
R_GRID = (0.5, 1.0, 2.0, 4.0)
PHASES = ("descent_s", "bottom_s", "ascent_s")
NAMES = ("brut", "One Euro", "Kalman (avant)", "RTS")

Rep = tuple[list[int], list[float | None], list[float | None]]  # t (us), raw, One Euro


def segment(frames: list[PoseFrame], config: dict, exercise: str = "squat") -> list[Rep]:
    joint = COUNTING_JOINT[exercise]
    raw_x = FeatureExtractor(config["visibility_min"])
    clean_x = FeatureExtractor(config["visibility_min"])
    cleaner, counter = Cleaner(config, exercise), RepCounter(config)
    raw_by_t: dict[int, float | None] = {}
    reps = []
    for f in frames:
        raw_by_t[f.t] = counting_angle(raw_x.process(f), joint)
        event = counter.update(clean_x.process(cleaner.update(f)), exercise)
        if event is not None and event.counted:
            ts = [g.t for g in event.features]
            reps.append(
                (
                    ts,
                    [raw_by_t.get(t) for t in ts],
                    [counting_angle(g, joint) for g in event.features],
                )
            )
    return reps


def tempo(ts: list[int], angles: list[float | None], band: float) -> RepTempo | None:
    return tempo_of_samples(
        [(t, a) for t, a in zip(ts, angles, strict=True) if a is not None], band
    )


def series(rep: Rep, q: float, r: float) -> dict[str, list[float | None]]:
    ts, raw, oe = rep
    seconds = [t / 1e6 for t in ts]
    return {
        "brut": raw,
        "One Euro": oe,
        "Kalman (avant)": kalman_filter(seconds, raw, q, r),
        "RTS": rts_smooth(seconds, raw, q, r),
    }


def run(config: dict, seeds: range, q: float, r: float) -> dict[str, Any]:
    band = float(config["tempo"]["bottom_band_deg"])
    errors: dict[str, dict[str, list[float]]] = {
        n: {k: [] for k in (*PHASES, "min_angle")} for n in NAMES
    }
    counted = expected = 0
    example = None
    for seed in seeds:
        rng = random.Random(seed)
        angles, _ = truth(rng)
        frames = jitter(synthetic_frames(angles, seed), rng)
        true_by_t = {f.t: a for f, a in zip(frames, angles, strict=True)}
        reps = segment(frames, config)
        expected += REPS
        counted += len(reps)
        for rep in reps:
            ts = rep[0]
            want = tempo(ts, [true_by_t[t] for t in ts], band)
            if want is None:
                continue
            curves = series(rep, q, r)
            if example is None:
                example = {
                    "t": [t / 1e6 for t in ts],
                    "truth": [true_by_t[t] for t in ts],
                    **curves,
                }
            for name, values in curves.items():
                got = tempo(ts, values, band)
                if got is None:
                    continue
                for k in PHASES:
                    errors[name][k].append(abs(getattr(got, k) - getattr(want, k)))
                errors[name]["min_angle"].append(abs(got.min_angle - want.min_angle))
    mae = {n: {k: float(np.mean(v)) for k, v in e.items()} for n, e in errors.items()}
    for n in NAMES:
        mae[n]["phases_mean_s"] = float(np.mean([mae[n][k] for k in PHASES]))
    return {
        "series": len(seeds),
        "reps_counted": f"{counted}/{expected}",
        "mae": mae,
        "example": example,
    }


def tune(config: dict) -> tuple[float, float, list[dict[str, float]]]:
    rows = []
    for q in Q_GRID:
        for r in R_GRID:
            m = run(config, TUNE, q, r)["mae"]["RTS"]
            rows.append(
                {"q": q, "r": r, "phases_mean_s": m["phases_mean_s"], "min_angle": m["min_angle"]}
            )
    best = min(rows, key=lambda row: row["phases_mean_s"])
    return best["q"], best["r"], rows


def real(config: dict, q: float, r: float) -> dict[str, Any]:
    band = float(config["tempo"]["bottom_band_deg"])
    out = {}
    for path in sorted((ROOT / "data" / "recordings").glob("*.csv")):
        if not path.with_suffix(".json").exists():
            continue
        frames, context = read_recording(path)
        reps = segment(frames, config, context["exercise"])
        if not reps:
            continue
        out[path.stem] = {}
        for name in NAMES:
            rows = []
            for rep in reps:
                t = tempo(rep[0], series(rep, q, r)[name], band)
                rows.append(
                    None
                    if t is None
                    else [
                        round(t.descent_s, 2),
                        round(t.bottom_s, 2),
                        round(t.ascent_s, 2),
                        round(t.min_angle, 1),
                    ]
                )
            out[path.stem][name] = rows
    return out


def figure(report: dict[str, Any], out: Path) -> None:
    fig, (a, b) = plt.subplots(1, 2, figsize=(12, 4.3))
    colours = {
        "brut": "#9aa5b1",
        "One Euro": "#1f6fb4",
        "Kalman (avant)": "#e0a030",
        "RTS": "#c0392b",
    }
    labels = ["descente", "pause basse", "remontée"]
    width = 0.2
    for i, n in enumerate(NAMES):
        vals = [1000 * report["mae"][n][k] for k in PHASES]
        xs = np.arange(3) + (i - 1.5) * width
        a.bar(xs, vals, width, color=colours[n], label=n)
        for x, v in zip(xs, vals, strict=True):
            a.text(x, v, f"{v:.0f}", ha="center", va="bottom", fontsize=7)
    a.set_xticks(range(3), labels)
    a.set(
        ylabel="erreur moyenne (ms)",
        title=f"(a) Durées des phases, {report['series']} séries (vérité connue)",
    )
    a.legend(fontsize=8)
    ex = report["example"]
    t0 = ex["t"][0]
    t = [x - t0 for x in ex["t"]]
    b.plot(t, ex["truth"], "k-", lw=2.5, label="vérité")
    for n in NAMES:
        b.plot(t, [np.nan if v is None else v for v in ex[n]], color=colours[n], lw=1.2, label=n)
    b.set(xlabel="temps (s)", ylabel="angle du genou (°)", title="(b) Une répétition de rapport")
    b.legend(fontsize=8)
    fig.suptitle(
        "D5 — Lissage hors ligne sans retard (Rauch-Tung-Striebel) pour le bilan", fontsize=10
    )
    fig.tight_layout()
    out.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(out, dpi=150)
    plt.close(fig)


def main() -> int:
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    q, r, grid = tune(config)
    print(f"tuned on {len(TUNE)} series: q={q} r={r}")
    report = run(config, REPORT, q, r)
    measured = real(config, q, r)
    figure(report, ROOT / "docs" / "figures" / "ablation_rts.png")
    result = {
        "q": q,
        "r": r,
        "grid": grid,
        "report": {k: v for k, v in report.items() if k != "example"},
        "real": measured,
    }
    (ROOT / "docs" / "results" / "ablation_rts.json").write_text(
        json.dumps(result, indent=1) + "\n"
    )
    print(f"report: reps counted {report['reps_counted']}")
    for n in NAMES:
        m = report["mae"][n]
        print(
            f"  {n:15s} descent {1000 * m['descent_s']:5.0f} ms  "
            f"bottom {1000 * m['bottom_s']:5.0f} ms  "
            f"ascent {1000 * m['ascent_s']:5.0f} ms  lowest angle {m['min_angle']:.2f} deg"
        )
    for rec, rows in measured.items():
        print(rec)
        for n, v in rows.items():
            print(f"  {n:15s} {v}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
