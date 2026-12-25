"""D2: how much does a turned camera distort the knee angle, and does Taylor's foreshortening
reconstruction give it back?

1. Synthetic 3D people (lab/train/synthetic.py bodies): 1.5 s standing still (calibration of
   the thigh and shin lengths, as the protocol's 2 s still start), then 4 squats.
   The camera is turned by a yaw of 0 to 60 deg from the pure profile. Two projections:
   orthographic (Taylor's hypothesis) and perspective from 2.5 m (a real phone).
   Pixel noise of each synthetic person (1 to 3 px for a torso of about 250 px).
   The true knee angle is the 3D angle; nothing is tuned (the bone lengths come from each clip).
2. Knee angle per image: 2D image angle (what the app measures) and Taylor (3D rebuilt).
   Measures per yaw: mean error over the squat images, error of the lowest angle of each
   repetition (the depth judged by the app), and how often the depth decision
   (lowest angle <= squat.angle_down) differs from the truth.
3. Real recording of s01 (profile, no truth): lowest angle per repetition from the 2D angle,
   Taylor and the 3D angle using the depth z given by ML Kit.

Run: PYTHONPATH=lab uv run python lab/eval/monocular_3d.py
Output: docs/results/monocular_3d.json, docs/figures/monocular_3d_taylor.png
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

from posecoach.core import load_thresholds
from posecoach.depth import angle_3d, bone_length, taylor_angle
from posecoach.recording import read_recording
from train.synthetic import FPS, person, standing_body

ROOT = Path(__file__).resolve().parents[2]
YAWS = tuple(range(0, 61, 5))
SEEDS = range(300, 340)
DISTANCE_M = 2.5
HIP, KNEE, ANKLE = 23, 25, 27
CALIB_S = 1.5


def clip(
    rng: random.Random,
) -> tuple[list[dict[int, tuple[float, float, float]]], list[float], float, float]:
    """3D bodies per image, true knee angle per image, scale (px/m), pixel noise."""
    p = person(rng)
    bodies = [standing_body(p, 178, 0, 0, 0.0, "forward", 0.0) for _ in range(int(CALIB_S * FPS))]
    for _ in range(4):
        n = round(rng.uniform(1.6, 2.4) * FPS)
        low = p.depth + rng.uniform(-5, 5)
        for i in range(n):
            b = (1 - math.cos(2 * math.pi * i / n)) / 2
            bodies.append(
                standing_body(p, 178 - (178 - low) * b, 35 * b, 25 * b, 0.0, "forward", 0.0)
            )
    truth = [angle_3d(b[HIP], b[KNEE], b[ANKLE]) or 0.0 for b in bodies]
    return bodies, truth, rng.uniform(380, 560), p.noise_px


def project(
    point: tuple[float, float, float], yaw_deg: float, scale: float, perspective: bool
) -> tuple[float, float]:
    y = math.radians(yaw_deg)
    h = (math.sin(y), 0.0, math.cos(y))  # image horizontal axis (profile: forward = right)
    d = (math.cos(y), 0.0, -math.sin(y))  # optical axis
    centre = (0.0, 0.9, 0.0)
    rel = tuple(point[i] - centre[i] for i in range(3))
    u = sum(rel[i] * h[i] for i in range(3))
    v = rel[1]
    if perspective:
        depth = DISTANCE_M + sum(rel[i] * d[i] for i in range(3))
        u, v = u * DISTANCE_M / depth, v * DISTANCE_M / depth
    return (scale * u, -scale * v)


def image_angle(a, b, c) -> float | None:
    return angle_3d((*a, 0.0), (*b, 0.0), (*c, 0.0))


def evaluate(yaw: float, perspective: bool, angle_down: float) -> dict[str, float]:
    errs = {"2d": [], "taylor": []}
    low_errs = {"2d": [], "taylor": []}
    wrong = {"2d": 0, "taylor": 0}
    reps = 0
    for seed in SEEDS:
        rng = random.Random(seed)
        bodies, truth, scale, noise = clip(rng)
        pts = []
        for body in bodies:
            pts.append(
                {
                    i: tuple(
                        c + rng.gauss(0, noise) for c in project(body[i], yaw, scale, perspective)
                    )
                    for i in (HIP, KNEE, ANKLE)
                }
            )
        calib = int(CALIB_S * FPS)
        thigh = bone_length([math.dist(p[HIP], p[KNEE]) for p in pts[:calib]])
        shin = bone_length([math.dist(p[KNEE], p[ANKLE]) for p in pts[:calib]])
        est = {
            "2d": [image_angle(p[HIP], p[KNEE], p[ANKLE]) for p in pts],
            "taylor": [taylor_angle(p[HIP], p[KNEE], p[ANKLE], thigh, shin) for p in pts],
        }
        squat = range(calib, len(pts))
        for k in est:
            errs[k] += [abs(est[k][i] - truth[i]) for i in squat if est[k][i] is not None]
        # Repetitions: 4 equal thirds of the squat part split at the standing points.
        bounds = (
            [calib]
            + [
                i
                for i in range(calib + 1, len(truth) - 1)
                if truth[i] >= truth[i - 1] and truth[i] > truth[i + 1] and truth[i] > 170
            ]
            + [len(truth)]
        )
        for s, e in zip(bounds, bounds[1:], strict=False):
            if e - s < 10:
                continue
            reps += 1
            t_low = min(truth[s:e])
            for k in est:
                vals = [v for v in est[k][s:e] if v is not None]
                e_low = min(vals)
                low_errs[k].append(e_low - t_low)
                wrong[k] += (e_low <= angle_down) != (t_low <= angle_down)
    return {
        "mae_2d": float(np.mean(errs["2d"])),
        "mae_taylor": float(np.mean(errs["taylor"])),
        "lowest_bias_2d": float(np.mean(low_errs["2d"])),
        "lowest_bias_taylor": float(np.mean(low_errs["taylor"])),
        "lowest_mae_2d": float(np.mean(np.abs(low_errs["2d"]))),
        "lowest_mae_taylor": float(np.mean(np.abs(low_errs["taylor"]))),
        "depth_wrong_2d": wrong["2d"] / reps,
        "depth_wrong_taylor": wrong["taylor"] / reps,
        "reps": reps,
    }


def real(config: dict) -> dict[str, Any]:
    out = {}
    vmin = config["visibility_min"]
    for path in sorted((ROOT / "data" / "recordings").glob("*.csv")):
        if not path.with_suffix(".json").exists():
            continue
        frames, context = read_recording(path)
        if context["exercise"] != "squat":
            continue
        w, h = frames[0].width, frames[0].height
        # Near leg: the side with the higher mean visibility of the knee.
        side = max(
            ((23, 25, 27), (24, 26, 28)),
            key=lambda s: sum(f.landmarks[s[1]].v for f in frames),
        )
        start = frames[0].t
        calib = [f for f in frames if f.t - start <= CALIB_S * 1e6]

        def px(f, i, w=w, h=h):
            p = f.landmarks[i]
            return (p.x * w, p.y * h) if p.v >= vmin else None

        def lengths(i, j, calib=calib):
            return [math.dist(px(f, i), px(f, j)) for f in calib if px(f, i) and px(f, j)]

        thigh, shin = bone_length(lengths(side[0], side[1])), bone_length(lengths(side[1], side[2]))
        rows = []
        for f in frames:
            a, b, c = (px(f, i) for i in side)
            if a is None or b is None or c is None or thigh is None or shin is None:
                continue
            z = [(f.landmarks[i].x * w, f.landmarks[i].y * h, f.landmarks[i].z * w) for i in side]
            rows.append(
                (f.t, image_angle(a, b, c), taylor_angle(a, b, c, thigh, shin), angle_3d(*z))
            )
        rows = np.array(rows, dtype=float)
        # Lowest angle of each repetition: local minima of the 2D angle below 120 deg.
        lows = []
        k = 0
        while k < len(rows):
            if rows[k, 1] < 120:
                e = k
                while e < len(rows) and rows[e, 1] < 120:
                    e += 1
                i = k + int(np.argmin(rows[k:e, 1]))
                lows.append([round(float(rows[i, j]), 1) for j in (1, 2, 3)])
                k = e
            else:
                k += 1
        out[path.stem] = {
            "side": "left" if side[0] == 23 else "right",
            "thigh_px": round(thigh or 0, 1),
            "shin_px": round(shin or 0, 1),
            "lowest_2d_taylor_mlkitz": lows,
            "mean_abs_taylor_minus_2d": float(np.nanmean(np.abs(rows[:, 2] - rows[:, 1]))),
            "mean_abs_mlkitz_minus_2d": float(np.nanmean(np.abs(rows[:, 3] - rows[:, 1]))),
        }
    return out


def figure(result: dict[str, Any], out: Path) -> None:
    fig, (a, b, c) = plt.subplots(1, 3, figsize=(15, 4.3))
    for proj, style in (("orthographic", "-"), ("perspective", "--")):
        rows = result[proj]
        yaws = [r["yaw"] for r in rows]
        a.plot(yaws, [r["mae_2d"] for r in rows], style, color="#c0392b", label=f"2D ({proj[:5]}.)")
        a.plot(
            yaws,
            [r["mae_taylor"] for r in rows],
            style,
            color="#1f6fb4",
            label=f"Taylor ({proj[:5]}.)",
        )
        b.plot(
            yaws,
            [r["lowest_bias_2d"] for r in rows],
            style,
            color="#c0392b",
            label=f"2D ({proj[:5]}.)",
        )
        b.plot(
            yaws,
            [r["lowest_bias_taylor"] for r in rows],
            style,
            color="#1f6fb4",
            label=f"Taylor ({proj[:5]}.)",
        )
        c.plot(
            yaws,
            [100 * r["depth_wrong_2d"] for r in rows],
            style,
            color="#c0392b",
            label=f"2D ({proj[:5]}.)",
        )
        c.plot(
            yaws,
            [100 * r["depth_wrong_taylor"] for r in rows],
            style,
            color="#1f6fb4",
            label=f"Taylor ({proj[:5]}.)",
        )
    a.set(
        xlabel="rotation de la caméra par rapport au profil (°)",
        ylabel="erreur moyenne de l'angle du genou (°)",
        title="(a) Erreur sur toutes les images de squat",
    )
    b.axhline(0, color="k", lw=0.8)
    b.set(
        xlabel="rotation (°)",
        ylabel="angle le plus bas mesuré − vrai (°)",
        title="(b) Biais sur la profondeur (point bas)",
    )
    c.set(
        xlabel="rotation (°)",
        ylabel="répétitions mal jugées (%)",
        title="(c) Décision « assez bas » erronée",
    )
    for ax in (a, b, c):
        ax.legend(fontsize=7)
        ax.grid(alpha=0.3)
    fig.suptitle(
        "D2 — Angle 2D contre reconstruction 3D par raccourcissement (Taylor 2000), simulation 3D",
        fontsize=10,
    )
    fig.tight_layout()
    out.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(out, dpi=150)
    plt.close(fig)


def main() -> int:
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    angle_down = float(config["squat"]["angle_down"])
    result: dict[str, Any] = {"seeds": len(SEEDS), "angle_down": angle_down}
    for proj in ("orthographic", "perspective"):
        result[proj] = []
        for yaw in YAWS:
            r = {"yaw": yaw, **evaluate(yaw, proj == "perspective", angle_down)}
            result[proj].append(r)
            print(
                f"{proj[:5]} yaw {yaw:2d}: "
                f"MAE 2D {r['mae_2d']:5.2f} Taylor {r['mae_taylor']:5.2f} | "
                f"lowest bias 2D {r['lowest_bias_2d']:+6.2f} "
                f"Taylor {r['lowest_bias_taylor']:+6.2f} | "
                f"depth wrong 2D {100 * r['depth_wrong_2d']:4.1f} % "
                f"Taylor {100 * r['depth_wrong_taylor']:4.1f} %"
            )
    result["real"] = real(config)
    for name, r in result["real"].items():
        print(name, r)
    figure(result, ROOT / "docs" / "figures" / "monocular_3d_taylor.png")
    (ROOT / "docs" / "results" / "monocular_3d.json").write_text(
        json.dumps(result, indent=1) + "\n"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
