"""D4: which ascent speed gives the right velocity loss (fatigue, F10)?

1. Synthetic profile skeleton (same figure and pixel noise as the A1 ablation) doing series of
   8 squats whose TRUE mean ascent speed falls linearly by 35 %; a short still pause at the
   bottom (0.1 to 0.25 s), image times jittered like the iPhone (25 images/s +- 4 ms).
   The true velocity loss of each repetition is therefore known.
2. Estimators of the ascent speed of a counted repetition (counting by the app's chain):
   - "raw 2 pts": lowest point to highest point after it, raw angle (finite difference over
     the whole ascent, the method of fatigue.py);
   - "One Euro 2 pts": the same on the app's filtered angle (what the app does today);
   - "SG 2 pts": the same on the Savitzky-Golay smoothed angle;
   - "SG peak": largest Savitzky-Golay slope after the lowest point (peak velocity);
   - "One Euro band" / "SG band": from the last image within `tempo.bottom_band_deg` of the
     bottom to the first image within the band of the top (the pause is excluded).
   Velocity loss VL_n = 100 (v_best - v_n) / v_best; a shape factor common to every rep cancels,
   so the truth is the same for every estimator.
3. The Savitzky-Golay window is tuned per estimator on TUNE seeds; REPORT seeds are distinct.
4. The real recordings of s01: velocity loss of each repetition per estimator (no truth).

Run: PYTHONPATH=lab uv run python lab/eval/ablation_velocity.py
Output: docs/results/ablation_velocity.json, docs/figures/ablation_velocity.png
"""

import json
import math
import random
import sys
from collections.abc import Callable
from pathlib import Path
from typing import Any

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from eval.ablation_filters import synthetic_frames
from posecoach.clean import Cleaner
from posecoach.core import PoseFrame, load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.recording import read_recording
from posecoach.reps import COUNTING_JOINT, RepCounter, counting_angle
from posecoach.savgol import savgol

ROOT = Path(__file__).resolve().parents[2]
FPS = 25
TUNE, REPORT = range(0, 15), range(500, 560)
WINDOWS = (5, 7, 9, 11, 13, 15, 19, 23, 27)
REPS, DROP = 8, 0.35
TOP, LOW = 175.0, 85.0

Series = tuple[list[float], list[float | None]]  # times (s), angles (deg)


def truth(rng: random.Random) -> tuple[list[float], list[float]]:
    """Knee angle per image and the true mean ascent speed of each repetition."""
    angles = [TOP] * int(1.5 * FPS)
    v0 = (TOP - LOW) / rng.uniform(0.55, 0.8)
    speeds = []
    for k in range(REPS):
        speed = v0 * (1 - DROP * k / (REPS - 1))
        speeds.append(speed)
        down, pause, up = rng.uniform(0.8, 1.1), rng.uniform(0.1, 0.25), (TOP - LOW) / speed
        n = round(down * FPS)
        angles += [TOP - (TOP - LOW) * (1 - math.cos(math.pi * i / n)) / 2 for i in range(n)]
        angles += [LOW] * round(pause * FPS)
        n = round(up * FPS)
        angles += [LOW + (TOP - LOW) * (1 - math.cos(math.pi * i / n)) / 2 for i in range(n)]
        angles += [TOP] * round(rng.uniform(0.6, 1.0) * FPS)
    return angles, speeds


def jitter(frames: list[PoseFrame], rng: random.Random) -> list[PoseFrame]:
    return [
        PoseFrame(
            round(k * 1e6 / FPS + rng.uniform(-4000, 4000)) if k else 0,
            f.landmarks,
            f.width,
            f.height,
        )
        for k, f in enumerate(frames)
    ]


def two_points(times: list[float], angles: list[float | None]) -> float | None:
    seen = [(t, a) for t, a in zip(times, angles, strict=True) if a is not None]
    if len(seen) < 2:
        return None
    low = min(range(len(seen)), key=lambda i: seen[i][1])
    after = seen[low:]
    top = max(range(len(after)), key=lambda i: after[i][1])
    dt, rise = after[top][0] - after[0][0], after[top][1] - after[0][1]
    return rise / dt if dt > 0 and rise > 0 else None


def band(times: list[float], angles: list[float | None], width: float) -> float | None:
    seen = [(t, a) for t, a in zip(times, angles, strict=True) if a is not None]
    if len(seen) < 2:
        return None
    low = min(range(len(seen)), key=lambda i: seen[i][1])
    low_angle = seen[low][1]
    top = max(range(low, len(seen)), key=lambda i: seen[i][1])
    top_angle = seen[top][1]
    start = max(i for i in range(low, top + 1) if seen[i][1] <= low_angle + width)
    ends = [j for j in range(start + 1, top + 1) if seen[j][1] >= top_angle - width]
    if not ends:
        return None
    end = ends[0]
    dt, rise = seen[end][0] - seen[start][0], seen[end][1] - seen[start][1]
    return rise / dt if dt > 0 and rise > 0 else None


def sg_peak(times: list[float], angles: list[float | None], window: int) -> float | None:
    smooth, slope = savgol(times, angles, window)
    seen = [i for i, a in enumerate(smooth) if a is not None]
    if not seen:
        return None
    low = min(seen, key=lambda i: smooth[i])  # type: ignore[arg-type, return-value]
    after = [slope[i] for i in seen if i >= low and slope[i] is not None]
    return max(after) if after else None


def estimators(config: dict, windows: dict[str, int]) -> dict[str, Callable[..., float | None]]:
    width = float(config["tempo"]["bottom_band_deg"])

    def sg(name: str, then: Callable[[list[float], list[float | None]], float | None]):
        return lambda raw, oe: then(raw[0], savgol(raw[0], raw[1], windows[name])[0])

    return {
        "raw 2 pts": lambda raw, oe: two_points(*raw),
        "One Euro 2 pts": lambda raw, oe: two_points(*oe),
        "SG 2 pts": sg("SG 2 pts", two_points),
        "SG peak": lambda raw, oe: sg_peak(raw[0], raw[1], windows["SG peak"]),
        "One Euro band": lambda raw, oe: band(*oe, width),
        "SG band": sg("SG band", lambda t, a: band(t, a, width)),
    }


SG_NAMES = ("SG 2 pts", "SG peak", "SG band")


def segment(
    frames: list[PoseFrame], config: dict, exercise: str = "squat"
) -> list[tuple[Series, Series]]:
    """Counted repetitions (counted by the app's chain) as (raw, One Euro) angle series."""
    joint = COUNTING_JOINT[exercise]
    raw_x, clean_x = (
        FeatureExtractor(config["visibility_min"]),
        FeatureExtractor(config["visibility_min"]),
    )
    cleaner, counter = Cleaner(config, exercise), RepCounter(config)
    raw_by_t: dict[int, float | None] = {}
    reps = []
    for f in frames:
        raw_by_t[f.t] = counting_angle(raw_x.process(f), joint)
        event = counter.update(clean_x.process(cleaner.update(f)), exercise)
        if event is not None and event.counted:
            ts = [g.t for g in event.features]
            times = [t / 1e6 for t in ts]
            raw = (times, [raw_by_t.get(t) for t in ts])
            oe = (times, [counting_angle(g, joint) for g in event.features])
            reps.append((raw, oe))
    return reps


def vl(speeds: list[float | None]) -> list[float | None]:
    best, out = 0.0, []
    for s in speeds:
        if s is None:
            out.append(None)
            continue
        best = max(best, s)
        out.append(100 * (best - s) / best)
    return out


def run(config: dict, seeds: range, windows: dict[str, int]) -> dict[str, Any]:
    funcs = estimators(config, windows)
    errors: dict[str, list[float]] = {k: [] for k in funcs}
    missed = {k: 0 for k in funcs}
    counted = expected = 0
    example = None
    for seed in seeds:
        rng = random.Random(seed)
        angles, speeds = truth(rng)
        frames = jitter(synthetic_frames(angles, seed), rng)
        reps = segment(frames, config)
        expected += REPS
        counted += len(reps)
        if len(reps) != REPS:
            continue  # VL needs the reps aligned with the truth
        true_vl = vl(list(speeds))
        for name, f in funcs.items():
            est = vl([f(raw, oe) for raw, oe in reps])
            for e, t in zip(est, true_vl, strict=True):
                if e is None:
                    missed[name] += 1
                else:
                    errors[name].append(abs(e - t))
            if example is None and name == list(funcs)[-1]:
                example = {
                    "truth": true_vl,
                    **{n: vl([g(raw, oe) for raw, oe in reps]) for n, g in funcs.items()},
                }
    return {
        "series": len(seeds),
        "reps_counted": f"{counted}/{expected}",
        "vl_mae_points": {k: float(np.mean(v)) for k, v in errors.items()},
        "vl_p90_points": {k: float(np.percentile(v, 90)) for k, v in errors.items()},
        "missed": missed,
        "example": example,
    }


def tune(config: dict) -> dict[str, int]:
    chosen = {}
    for name in SG_NAMES:
        scores = {}
        for w in WINDOWS:
            r = run(config, TUNE, {n: w for n in SG_NAMES})
            scores[w] = r["vl_mae_points"][name]
        chosen[name] = min(scores, key=scores.get)
        print(f"tune {name}: " + ", ".join(f"w={w} {s:.2f}" for w, s in scores.items()))
    return chosen


def real(config: dict, windows: dict[str, int]) -> dict[str, Any]:
    funcs = estimators(config, windows)
    out = {}
    for path in sorted((ROOT / "data" / "recordings").glob("*.csv")):
        if not path.with_suffix(".json").exists():
            continue
        frames, context = read_recording(path)
        reps = segment(frames, config, context["exercise"])
        out[path.stem] = {
            name: [None if v is None else round(v, 1) for v in vl([f(raw, oe) for raw, oe in reps])]
            for name, f in funcs.items()
        }
    return out


def figure(report: dict[str, Any], measured: dict[str, Any], out: Path) -> None:
    fig, (a, b) = plt.subplots(1, 2, figsize=(12, 4.3))
    names = list(report["vl_mae_points"])
    vals = [report["vl_mae_points"][n] for n in names]
    colours = ["#9aa5b1", "#1f6fb4", "#e0a030", "#8e44ad", "#16a085", "#c0392b"]
    a.bar(range(len(names)), vals, color=colours)
    for i, v in enumerate(vals):
        a.text(i, v, f"{v:.1f}", ha="center", va="bottom", fontsize=8)
    a.set_xticks(range(len(names)), [n.replace(" ", "\n", 1) for n in names], fontsize=8)
    a.set(
        ylabel="erreur moyenne sur la perte\nde vitesse (points de %)",
        title=f"(a) Simulation, {report['series']} séries de {REPS} squats (vérité connue)",
    )
    ex = report["example"]
    k = np.arange(1, REPS + 1)
    b.plot(k, ex["truth"], "k-o", lw=2, label="vérité")
    for n, c in zip(names, colours, strict=True):
        b.plot(k, [np.nan if v is None else v for v in ex[n]], "-", color=c, lw=1.2, label=n)
    b.set(xlabel="répétition", ylabel="perte de vitesse (%)", title="(b) Une série de rapport")
    b.legend(fontsize=7)
    fig.suptitle(
        "D4 — Vitesse de remontée : différences finies, One Euro, Savitzky-Golay", fontsize=10
    )
    fig.tight_layout()
    out.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(out, dpi=150)
    plt.close(fig)


def main() -> int:
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    windows = tune(config)
    print("chosen windows:", windows)
    tuned = run(config, TUNE, windows)
    report = run(config, REPORT, windows)
    measured = real(config, windows)
    figure(report, measured, ROOT / "docs" / "figures" / "ablation_velocity.png")
    result = {
        "windows": windows,
        "tune": {k: v for k, v in tuned.items() if k != "example"},
        "report": report,
        "real": measured,
    }
    (ROOT / "docs" / "results" / "ablation_velocity.json").write_text(
        json.dumps(result, indent=1) + "\n"
    )
    print(f"report: reps counted {report['reps_counted']}")
    for n in report["vl_mae_points"]:
        print(
            f"  {n:15s} VL MAE {report['vl_mae_points'][n]:5.2f} pts, "
            f"p90 {report['vl_p90_points'][n]:5.2f}, unmeasured {report['missed'][n]}"
        )
    for rec, r in measured.items():
        print(rec)
        for n, v in r.items():
            print(f"  {n:15s} {v}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
