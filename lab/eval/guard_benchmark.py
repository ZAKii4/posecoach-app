"""D1: does the skeleton guard find the classic pose-estimator failures, and leave the rest alone?

1. Smooth synthetic clips (front and profile squats, arms still or moving smoothly; the
   classifier's generator is not used because its arm postures change in one image on purpose).
2. Known corruptions are injected: left/right swaps of the legs or the arms lasting 1 to 6
   images, and spikes (one knee, ankle, elbow or wrist thrown 0.3 to 1 torso length away
   for one image). Ground truth is therefore known image by image.
3. Measures: detection precision and recall, and the joint position error against the clean
   skeleton, raw and guarded, before and after the One Euro filter (a swap smeared by the
   filter is worse than a swap). Clean clips and the real recordings measure false alarms.
Tuning: `residual_max` x `bone_tolerance` on a grid, best spike F1 with no false alarm on the
clean tuning clips. Tuning seeds (TUNE) and report seeds (REPORT) are distinct.

Run: PYTHONPATH=lab uv run python lab/eval/guard_benchmark.py [--tune]
Output: docs/results/guard.json, docs/figures/guard_benchmark.png
"""

import json
import math
import random
import sys
from pathlib import Path
from typing import Any

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.guard import JOINTS, LIMBS, SkeletonGuard
from posecoach.recording import read_recording
from posecoach.stabilizer import Stabilizer
from train.synthetic import FPS, camera, person, project, standing_body

ROOT = Path(__file__).resolve().parents[2]
TUNE = range(0, 20)
REPORT = range(1000, 1060)
GRID = {"residual_max": (0.2, 0.3, 0.4, 0.6), "bone_tolerance": (0.15, 0.25, 0.4, 0.6)}
WATCHED = (23, 24, 25, 26, 27, 28, 11, 12, 13, 14, 15, 16)


def smooth_clip(rng: random.Random, view: str, seconds: float = 12.0) -> list[PoseFrame]:
    """Squats of 1.4 to 2.6 s between standing pauses, everything continuous in time."""
    p = person(rng)
    cam = camera(rng, view)
    arms = rng.choice(["forward", "hips", "crossed", "down"])
    period = rng.uniform(1.4, 2.6)
    depth = rng.uniform(70, 110)
    frames = []
    for k in range(round(seconds * FPS)):
        t = k / FPS
        phase = (t % (period + 0.8)) / period
        b = (1 - math.cos(2 * math.pi * phase)) / 2 if phase < 1 else 0.0
        sway = 0.01 * math.sin(0.9 * t)
        body = standing_body(p, 175 - (175 - depth) * b, 35 * b, 25 * b, 0.0, arms, sway)
        f = project(body, cam, rng, p.noise_px)
        frames.append(PoseFrame(round(t * 1e6), f.landmarks, f.width, f.height))
    return frames


def swapped(frame: PoseFrame, limb: str) -> PoseFrame:
    points = list(frame.landmarks)
    for i, j in zip(*LIMBS[limb], strict=True):
        points[i], points[j] = points[j], points[i]
    return PoseFrame(frame.t, tuple(points), frame.width, frame.height)


def corrupt(
    rng: random.Random, frames: list[PoseFrame], torso_px: float
) -> tuple[list[PoseFrame], dict[int, str], dict[int, int]]:
    """Injected swaps {image: limb} and spikes {image: point}."""
    out = list(frames)
    swaps: dict[int, str] = {}
    spikes: dict[int, int] = {}
    k = FPS  # one clean second first
    while k < len(frames) - 10:
        k += rng.randint(15, 45)
        if k >= len(frames) - 10:
            break
        if rng.random() < 0.5:
            limb = rng.choice(list(LIMBS))
            for i in range(k, min(k + rng.randint(1, 6), len(frames))):
                out[i] = swapped(out[i], limb)
                swaps[i] = limb
        else:
            point = rng.choice(JOINTS)
            f = out[k]
            angle = rng.uniform(0, 2 * math.pi)
            dist = rng.uniform(0.3, 1.0) * torso_px
            p = f.landmarks[point]
            moved = Landmark(
                p.x + dist * math.cos(angle) / f.width,
                p.y + dist * math.sin(angle) / f.height,
                0.0,
                p.v,
            )
            points = list(f.landmarks)
            points[point] = moved
            out[k] = PoseFrame(f.t, tuple(points), f.width, f.height)
            spikes[k] = point
    return out, swaps, spikes


def torso_px(frame: PoseFrame) -> float:
    def px(i: int) -> tuple[float, float]:
        return (frame.landmarks[i].x * frame.width, frame.landmarks[i].y * frame.height)

    mid = lambda a, b: ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)  # noqa: E731
    return math.dist(mid(px(11), px(12)), mid(px(23), px(24)))


def position_error(a: PoseFrame, truth: PoseFrame, scale: float, vmin: float) -> float:
    """Mean distance (torso lengths) of the watched points shown in `a`; hidden = no error."""
    errors = [
        math.dist(
            (a.landmarks[i].x * a.width, a.landmarks[i].y * a.height),
            (truth.landmarks[i].x * a.width, truth.landmarks[i].y * a.height),
        )
        / scale
        for i in WATCHED
        if a.landmarks[i].v >= vmin and truth.landmarks[i].v >= vmin
    ]
    return float(np.mean(errors)) if errors else 0.0


def run(config: dict, seeds: range) -> dict[str, Any]:
    vmin = config["visibility_min"]
    counts = {"swap_tp": 0, "swap_fp": 0, "swap_fn": 0, "spike_tp": 0, "spike_fp": 0, "spike_fn": 0}
    clean_alarms = clean_images = 0
    keys = ("raw", "guard", "clean_smooth", "raw_smooth", "guard_smooth")
    err: dict[str, list[float]] = {k: [] for k in keys}
    for seed in seeds:
        rng = random.Random(seed)
        view = "face" if seed % 3 else "profil"
        clean = smooth_clip(rng, view)
        guard = SkeletonGuard(config)
        for f in clean:
            _, report = guard.update(f)
            clean_alarms += bool(report.swapped or report.rejected)
            clean_images += 1
        scale = float(np.median([torso_px(f) for f in clean]))
        bad, swaps, spikes = corrupt(rng, clean, scale)
        guard = SkeletonGuard(config)
        smooth_raw, smooth_guard, smooth_clean = (Stabilizer(config) for _ in range(3))
        for k, (f, truth) in enumerate(zip(bad, clean, strict=True)):
            g, report = guard.update(f)
            if view == "face" or k not in swaps:  # in profile a swap is invisible: not scored
                found = k in swaps and swaps[k] in report.swapped
                counts["swap_tp"] += found
                counts["swap_fn"] += k in swaps and not found
                counts["swap_fp"] += bool(report.swapped) and k not in swaps
            hit = k in spikes and spikes[k] in report.rejected
            counts["spike_tp"] += hit
            counts["spike_fn"] += k in spikes and not hit
            counts["spike_fp"] += len(report.rejected) - hit
            sr, sg = smooth_raw.update(f), smooth_guard.update(g)
            err["raw"].append(position_error(f, truth, scale, vmin))
            err["guard"].append(position_error(g, truth, scale, vmin))
            err["clean_smooth"].append(
                position_error(smooth_clean.update(truth), truth, scale, vmin)
            )
            err["raw_smooth"].append(position_error(sr, truth, scale, vmin))
            err["guard_smooth"].append(position_error(sg, truth, scale, vmin))

    def ratio(a: int, b: int) -> float | None:
        return None if b == 0 else a / b

    return {
        "clips": len(seeds),
        "swap_recall": ratio(counts["swap_tp"], counts["swap_tp"] + counts["swap_fn"]),
        "swap_precision": ratio(counts["swap_tp"], counts["swap_tp"] + counts["swap_fp"]),
        "spike_recall": ratio(counts["spike_tp"], counts["spike_tp"] + counts["spike_fn"]),
        "spike_precision": ratio(counts["spike_tp"], counts["spike_tp"] + counts["spike_fp"]),
        "counts": counts,
        "clean_false_alarm_rate": clean_alarms / clean_images,
        "mean_error_torso": {k: float(np.mean(v)) for k, v in err.items()},
        "p99_error_torso": {k: float(np.percentile(v, 99)) for k, v in err.items()},
        "series": err,
    }


def real(config: dict, folder: Path) -> dict[str, Any]:
    out = {}
    for path in sorted(folder.glob("*.csv")):
        if not path.with_suffix(".json").exists():
            continue
        frames, _ = read_recording(path)
        guard = SkeletonGuard(config)
        swaps = spikes = 0
        for f in frames:
            _, report = guard.update(f)
            swaps += bool(report.swapped)
            spikes += len(report.rejected)
        out[path.stem] = {"images": len(frames), "swap_images": swaps, "rejected_points": spikes}
    return out


def figure(result: dict[str, Any], out: Path) -> None:
    fig, (a, b) = plt.subplots(1, 2, figsize=(11, 4))
    series = result["series"]
    n = min(900, len(series["raw"]))
    t = np.arange(n) / FPS
    a.plot(t, series["raw_smooth"][:n], color="#d62728", lw=1, label="brut puis One Euro")
    a.plot(t, series["guard_smooth"][:n], color="#2ca02c", lw=1.2, label="garde puis One Euro")
    a.set(
        xlabel="temps (s), clips de rapport mis bout à bout",
        ylabel="erreur de position (longueurs de tronc)",
        title="(a) Inversions et points aberrants injectés",
    )
    a.legend(fontsize=8)
    keys = ["raw", "guard", "raw_smooth", "guard_smooth", "clean_smooth"]
    labels = ["brut", "garde", "brut\n+ One Euro", "garde\n+ One Euro", "sans défaut\n+ One Euro"]
    vals = [result["mean_error_torso"][k] for k in keys]
    b.bar(labels, vals, color=["#d62728", "#2ca02c", "#ff9896", "#98df8a", "#7f7f7f"])
    for i, v in enumerate(vals):
        b.text(i, v, f"{v:.4f}", ha="center", va="bottom", fontsize=8)
    b.set(ylabel="erreur moyenne (longueurs de tronc)", title="(b) Erreur moyenne, 60 clips")
    b.tick_params(axis="x", labelsize=8)
    fig.suptitle("D1 — Garde du squelette (simulation contrôlée, vérité connue)", fontsize=10)
    fig.tight_layout()
    out.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(out, dpi=150)
    plt.close(fig)


def f1(r: dict[str, Any]) -> float:
    p, q = r["spike_precision"] or 0.0, r["spike_recall"] or 0.0
    return 0.0 if p + q == 0 else 2 * p * q / (p + q)


def tune_grid(config: dict) -> list[dict[str, Any]]:
    rows = []
    for residual in GRID["residual_max"]:
        for tolerance in GRID["bone_tolerance"]:
            guard = {**config["guard"], "residual_max": residual, "bone_tolerance": tolerance}
            r = run({**config, "guard": guard}, TUNE)
            rows.append(
                {
                    "residual_max": residual,
                    "bone_tolerance": tolerance,
                    "spike_f1": f1(r),
                    "spike_recall": r["spike_recall"],
                    "spike_precision": r["spike_precision"],
                    "swap_recall": r["swap_recall"],
                    "clean_false_alarm_rate": r["clean_false_alarm_rate"],
                }
            )
    return rows


def main(argv: list[str]) -> int:
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    grid = tune_grid(config) if "--tune" in argv else None
    if grid is not None:
        ok = [r for r in grid if r["clean_false_alarm_rate"] == 0]
        best = max(ok, key=lambda r: r["spike_f1"])
        for r in grid:
            print({k: round(v, 3) if isinstance(v, float) else v for k, v in r.items()})
        print("best on the tuning clips:", best)
    tune = run(config, TUNE)
    report = run(config, REPORT)
    measured = real(config, ROOT / "data" / "recordings")
    figure(report, ROOT / "docs" / "figures" / "guard_benchmark.png")
    keep = {k: v for k, v in report.items() if k != "series"}
    result = {
        "grid": grid,
        "tune": {k: v for k, v in tune.items() if k != "series"},
        "report": keep,
        "real": measured,
    }
    (ROOT / "docs" / "results" / "guard.json").write_text(json.dumps(result, indent=1) + "\n")
    for name, r in (("tune", tune), ("report", report)):
        print(
            f"{name}: swaps recall {r['swap_recall']:.3f} precision {r['swap_precision']:.3f}; "
            f"spikes recall {r['spike_recall']:.3f} precision {r['spike_precision']:.3f}; "
            f"clean false alarms {100 * r['clean_false_alarm_rate']:.2f} % of images"
        )
        e = r["mean_error_torso"]
        print("  mean error (torso): " + ", ".join(f"{k} {v:.4f}" for k, v in e.items()))
    for name, r in measured.items():
        print(f"real {name}: {r}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
