"""A3: ML Kit (iPhone) against MediaPipe (lab) on the same take: agreement of the angles.

The two recordings do not start at the same instant. Both angle series are resampled on a
common grid, and the shift is found by cross-correlation of the main angle (knee for squats,
elbow for dips), refined below one grid step by a parabola through the peak. Then, for every
joint angle: MAE, RMSE and Bland-Altman (bias, 95 % limits of agreement = bias +- 1.96 SD).

Procedure (one take, two extractors): film the take with the app (ML Kit CSV) while a second
phone films it; extract the video with
    uv run python lab/extract/extract_pose.py VIDEO --out /tmp/mp.csv --subject s01 ...
then run
    PYTHONPATH=lab uv run python lab/eval/compare_extractors.py MLKIT.csv /tmp/mp.csv
Output: docs/figures/<mlkit name>_vs_mediapipe.png and docs/results/<mlkit name>_vs_mediapipe.json.
Parameters: `extractor_comparison` in config/thresholds.json.
"""

import json
import math
import sys
from pathlib import Path

import matplotlib
import numpy as np

matplotlib.use("Agg")
import matplotlib.pyplot as plt

from posecoach.core import load_thresholds
from posecoach.features import JOINTS, FeatureExtractor
from posecoach.recording import read_recording

ROOT = Path(__file__).resolve().parents[2]
ANGLES = (*JOINTS, "trunk")
MAIN = {"squat": "knee_l", "jump_squat": "knee_l", "dips": "elbow_l"}


def angle_series(path: Path, config: dict) -> tuple[dict, dict[str, list]]:
    """Context and, per angle, [(seconds, degrees | None)] of one recording."""
    frames, context = read_recording(path)
    extractor = FeatureExtractor(config["visibility_min"])
    series: dict[str, list] = {name: [] for name in ANGLES}
    t0 = frames[0].t
    for frame in frames:
        features = extractor.process(frame)
        for name in ANGLES:
            series[name].append(((frame.t - t0) / 1e6, features.angles.get(name)))
    return context, series


def resample(samples: list[tuple[float, float | None]], step: float) -> np.ndarray:
    """Linear interpolation on a grid of `step` s from 0; NaN across gaps longer than 2 steps."""
    known = [(t, v) for t, v in samples if v is not None and math.isfinite(v)]
    if len(known) < 2:
        return np.full(1, np.nan)
    t = np.array([s[0] for s in known])
    v = np.array([s[1] for s in known])
    grid = np.arange(0, t[-1] + step / 2, step)
    out = np.interp(grid, t, v, left=np.nan, right=np.nan)
    after = np.searchsorted(t, grid)
    before = np.clip(after - 1, 0, len(t) - 1)
    after = np.clip(after, 0, len(t) - 1)
    out[(t[after] - t[before]) > 2 * step] = np.nan
    return out


def correlation(a: np.ndarray, b: np.ndarray, lag: int) -> tuple[float, int]:
    """Pearson correlation of a[i] with b[i - lag] on the samples both have; (r, overlap)."""
    if lag >= 0:
        x, y = a[lag:], b[: len(a) - lag] if len(a) - lag > 0 else b[:0]
    else:
        x, y = a[: len(b) + lag] if len(b) + lag > 0 else a[:0], b[-lag:]
    n = min(len(x), len(y))
    x, y = x[:n], y[:n]
    ok = ~(np.isnan(x) | np.isnan(y))
    if ok.sum() < 3 or np.std(x[ok]) == 0 or np.std(y[ok]) == 0:
        return -math.inf, int(ok.sum())
    return float(np.corrcoef(x[ok], y[ok])[0, 1]), int(ok.sum())


def best_lag(
    a: np.ndarray, b: np.ndarray, step: float, max_lag_s: float, min_overlap: int
) -> float:
    """Shift in seconds such that a(t) ~ b(t - shift), refined by a parabola through the peak."""
    lags = range(-round(max_lag_s / step), round(max_lag_s / step) + 1)
    scores = {}
    for k in lags:
        r, overlap = correlation(a, b, k)
        if overlap >= min_overlap and math.isfinite(r):
            scores[k] = r
    if not scores:
        raise ValueError("the two recordings do not overlap enough to be synchronized")
    k = max(scores, key=scores.get)
    left, right = scores.get(k - 1), scores.get(k + 1)
    offset = 0.0
    if left is not None and right is not None and (curve := left - 2 * scores[k] + right) < 0:
        offset = 0.5 * (left - right) / curve
    return (k + offset) * step


def shift(b: np.ndarray, seconds: float, step: float, length: int) -> np.ndarray:
    """b delayed by `seconds` (linear interpolation), on `length` grid points."""
    grid = np.arange(length) * step - seconds
    src = np.arange(len(b)) * step
    ok = ~np.isnan(b)
    if ok.sum() < 2:
        return np.full(length, np.nan)
    out = np.interp(grid, src[ok], b[ok], left=np.nan, right=np.nan)
    # keep gaps: a grid point next to a NaN of b stays NaN
    nearest = np.clip(np.round(grid / step).astype(int), 0, len(b) - 1)
    out[np.isnan(b[nearest])] = np.nan
    return out


def agreement(a: np.ndarray, b: np.ndarray) -> dict | None:
    """MAE, RMSE, Bland-Altman bias and 95 % limits of agreement of b - a (None if < 3 pairs)."""
    n = min(len(a), len(b))
    d = b[:n] - a[:n]
    d = d[~np.isnan(d)]
    if len(d) < 3:
        return None
    bias, sd = float(d.mean()), float(d.std(ddof=1))
    return {
        "n": len(d),
        "mae": float(np.abs(d).mean()),
        "rmse": float(np.sqrt((d**2).mean())),
        "bias": bias,
        "loa": [bias - 1.96 * sd, bias + 1.96 * sd],
    }


def compare(mlkit: Path, mediapipe: Path, config: dict) -> dict:
    params = config["extractor_comparison"]
    step = 1 / params["grid_hz"]
    context, a_series = angle_series(mlkit, config)
    _, b_series = angle_series(mediapipe, config)
    main = MAIN.get(context["exercise"], "knee_l")
    a = {n: resample(a_series[n], step) for n in ANGLES}
    b = {n: resample(b_series[n], step) for n in ANGLES}
    lag = best_lag(a[main], b[main], step, params["max_lag_s"], params["min_overlap"])
    aligned = {n: shift(b[n], lag, step, len(a[n])) for n in ANGLES}
    return {
        "mlkit": mlkit.name,
        "mediapipe": mediapipe.name,
        "main_angle": main,
        "shift_s": lag,
        "angles": {n: agreement(a[n], aligned[n]) for n in ANGLES},
        "_curves": (step, a[main], aligned[main]),
    }


def figure(result: dict, out: Path) -> None:
    step, a, b = result["_curves"]
    main = result["main_angle"]
    fig, (p, q, r) = plt.subplots(1, 3, figsize=(14, 4))
    t = np.arange(len(a)) * step
    p.plot(t, a, label="ML Kit (iPhone)", color="#1f6fb4")
    p.plot(t, b[: len(a)], label="MediaPipe (labo)", color="#e07b00", alpha=0.8)
    p.set(
        xlabel="temps (s)",
        ylabel=f"{main} (°)",
        title=f"(a) {main} après synchronisation ({result['shift_s']:+.2f} s)",
    )
    p.legend(fontsize=8)
    ok = ~(np.isnan(a) | np.isnan(b[: len(a)]))
    mean, diff = (a[ok] + b[: len(a)][ok]) / 2, b[: len(a)][ok] - a[ok]
    q.scatter(mean, diff, s=6, alpha=0.5, color="#1f6fb4")
    ag = result["angles"][main]
    if ag:
        q.axhline(ag["bias"], color="#333", lw=1, label=f"biais {ag['bias']:+.1f}°")
        for limit in ag["loa"]:
            q.axhline(limit, color="#c0392b", ls="--", lw=1)
        q.legend(fontsize=8)
    q.set(
        xlabel="moyenne des deux (°)",
        ylabel="MediaPipe − ML Kit (°)",
        title=f"(b) Bland-Altman, {main}",
    )
    names = [n for n, v in result["angles"].items() if v]
    r.barh(names, [result["angles"][n]["mae"] for n in names], color="#2a9d4a")
    r.set(xlabel="erreur absolue moyenne (°)", title="(c) Écart par angle")
    fig.tight_layout()
    fig.savefig(out, dpi=150)


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    mlkit, mediapipe = Path(argv[0]), Path(argv[1])
    result = compare(mlkit, mediapipe, load_thresholds(ROOT / "config" / "thresholds.json"))
    name = f"{mlkit.stem}_vs_mediapipe"
    figure(result, ROOT / "docs" / "figures" / f"{name}.png")
    result.pop("_curves")
    (ROOT / "docs" / "results" / f"{name}.json").write_text(json.dumps(result, indent=1) + "\n")
    print(f"shift {result['shift_s']:+.3f} s (MediaPipe later than ML Kit when positive)")
    for n, v in result["angles"].items():
        if v:
            print(
                f"  {n:11s} n={v['n']:4d} MAE {v['mae']:5.1f}°  RMSE {v['rmse']:5.1f}°  "
                f"bias {v['bias']:+5.1f}°  LoA [{v['loa'][0]:+.1f} ; {v['loa'][1]:+.1f}]"
            )
    print(f"docs/figures/{name}.png written")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
