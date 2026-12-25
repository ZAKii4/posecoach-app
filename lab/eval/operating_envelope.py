"""Operating envelope: how far can the whole chain be pushed before its answers go wrong?

The chain is the one of the app: guard (D1), One Euro (A1), features, counter, posture rules,
tempo, jump height. The movement is continuous in time with a known truth, then sampled by a
simulated camera; three degradations are swept one at a time, everything else staying nominal
(25 images/s, noise of the real skeleton, no loss):
1. rate of the analysed images, 30 down to 4 images/s;
2. lost images (nobody found), 0 to 40 %, at random or in bursts of 0.2 to 0.6 s;
3. noise of the points, sigma 0.001 to 0.025 (share of the image width; white, so harsher for the
   angles than the slow drift of a real skeleton).
Three movements: squats at a normal tempo (about 2.8 s), fast squats (about 1.1 s), jump squats. A
squat series has 8 attempts in random order: 4 correct, 2 with the trunk too low, 2 too shallow
(which must not be counted). NO THRESHOLD IS TUNED HERE and the people are simulated.

Run: PYTHONPATH=lab uv run python lab/eval/operating_envelope.py   (about a minute)
Output: docs/results/operating_envelope.json, docs/figures/operating_envelope.png
"""

import json
import math
import random
import statistics
import sys
from collections.abc import Callable
from dataclasses import dataclass
from multiprocessing import Pool
from pathlib import Path
from typing import Any

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

from posecoach.clean import Cleaner
from posecoach.core import PoseFrame, load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.form import FormChecker
from posecoach.jump_height import GRAVITY, jump_height
from posecoach.reps import RepCounter, counting_angle
from posecoach.tempo import rep_tempo
from train.synthetic import WIDTH, Camera, camera, person, project, standing_body

ROOT = Path(__file__).resolve().parents[2]
NOMINAL = {"fps": 25.0, "loss": 0.0, "burst": False, "sigma": 0.0035}
RATES = (30, 25, 20, 15, 12, 9, 7.5, 6, 4)
LOSSES = (0.0, 0.05, 0.10, 0.15, 0.20, 0.25, 0.30, 0.35, 0.40)
SIGMAS = (0.001, 0.0035, 0.005, 0.0075, 0.010, 0.015, 0.020, 0.025)
MOVES = ("squat", "squat_rapide", "jump_squat")
SERIES = 40  # simulated series per movement and level
TARGET_MAE = 0.10  # requirement F3
TOP = 175.0
# (descent, pause, ascent, rest at the top), seconds.
TEMPO = {
    "squat": ((0.8, 1.1), (0.1, 0.25), (0.6, 0.9), (0.5, 1.0)),
    "squat_rapide": ((0.40, 0.50), (0.03, 0.08), (0.35, 0.45), (0.15, 0.30)),
}


@dataclass(frozen=True)
class Attempt:
    start: float  # seconds
    end: float
    codes: frozenset[str]  # expected error codes
    counted: bool
    descent_s: float | None = None
    low: float | None = None  # lowest knee angle, degrees
    height_m: float | None = None


Pose = tuple[float, float, float]  # knee (deg), trunk lean (deg), lift of the feet (m)


def smooth(u: float) -> float:
    """0 to 1 with a still start and end."""
    return (1 - math.cos(math.pi * min(max(u, 0.0), 1.0))) / 2


def chain_descent(down: float, low: float) -> float:
    """True duration of what the chain calls the descent: a repetition opens when the knee passes
    150 degrees (angle_up - hysteresis_margin) and its bottom is the band low + 5 (tempo.py)."""
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    opens = config["squat"]["angle_up"] - config["reps"]["hysteresis_margin"]

    def when(angle: float) -> float:
        return math.acos(1 - 2 * (TOP - angle) / (TOP - low)) / math.pi

    return down * (when(low + config["tempo"]["bottom_band_deg"]) - when(opens))


def squats(rng: random.Random, move: str) -> tuple[Callable[[float], Pose], list[Attempt]]:
    kinds = ["ok"] * 4 + ["trunk"] * 2 + ["depth"] * 2
    rng.shuffle(kinds)
    now, parts, attempts = 1.5, [], []
    for kind in kinds:
        down, pause, up, rest = (rng.uniform(*r) for r in TEMPO[move])
        low = rng.uniform(116, 124) if kind == "depth" else rng.uniform(78, 90)
        lean = rng.uniform(55, 62) if kind == "trunk" else rng.uniform(22, 32)
        parts.append((now, down, pause, up, low, lean))
        codes = frozenset() if kind == "ok" else frozenset({kind})
        attempts.append(
            Attempt(
                now, now + down + pause + up, codes, kind != "depth", chain_descent(down, low), low
            )
        )
        now += down + pause + up + rest

    def pose(t: float) -> Pose:
        for start, down, pause, up, low, lean in parts:
            if start <= t < start + down + pause + up:
                b = smooth((t - start) / down) - smooth((t - start - down - pause) / up)
                return TOP - (TOP - low) * b, 3 + (lean - 3) * b, 0.0
        return TOP, 3.0, 0.0

    return pose, attempts


def jumps(rng: random.Random) -> tuple[Callable[[float], Pose], list[Attempt]]:
    """Six jumps: crouch, extension, ballistic flight, soft landing, standing."""
    now, parts, attempts = 1.5, [], []
    for _ in range(6):
        crouch, push, flight = rng.uniform(0.4, 0.6), rng.uniform(0.2, 0.3), rng.uniform(0.32, 0.48)
        landing, rest, low = 0.5, rng.uniform(0.9, 1.4), rng.uniform(85, 100)
        parts.append((now, crouch, push, flight, landing, low))
        end = now + crouch + push + flight + landing
        attempts.append(
            Attempt(now, end + rest, frozenset(), True, height_m=GRAVITY * flight**2 / 8)
        )
        now = end + rest

    def pose(t: float) -> Pose:
        for start, crouch, push, flight, landing, low in parts:
            u = t - start
            if not 0 <= u < crouch + push + flight + landing:
                continue
            if u < crouch + push:
                b = smooth(u / crouch) - smooth((u - crouch) / push)
                return TOP - (TOP - low) * b, 3 + 27 * b, 0.0
            u -= crouch + push
            if u < flight:
                return TOP, 3.0, GRAVITY / 2 * u * (flight - u)
            b = math.sin(math.pi * (u - flight) / landing)
            return TOP - 50 * b, 3 + 17 * b, 0.0
        return TOP, 3.0, 0.0

    return pose, attempts


def lost(times: list[float], loss: float, burst: bool, rng: random.Random) -> list[bool]:
    """Which images have no skeleton: at random, or in bursts covering the same share."""
    if not burst or loss == 0:
        return [rng.random() < loss for _ in times]
    out = [False] * len(times)
    if len(times) < 2:
        return out
    while sum(out) < loss * len(times):
        start = rng.uniform(times[0], times[-1])
        end = start + rng.uniform(0.2, 0.6)
        for i, t in enumerate(times):
            if start <= t < end and sum(out) < loss * len(times):
                out[i] = True
    return out


def film(
    move: str, seed: int, fps: float, loss: float, burst: bool, sigma: float
) -> tuple[list[PoseFrame], list[Attempt]]:
    """Images of one simulated person; the movement does not depend on the degradation."""
    rng = random.Random(f"{move}-{seed}")
    body, cam = person(rng), camera(rng, "profil")
    cam = Camera(cam.view, cam.facing, cam.scale, WIDTH / 2, cam.floor)
    pose, attempts = jumps(rng) if move == "jump_squat" else squats(rng, move)
    seen = random.Random(f"{move}-{seed}-camera")
    end, t, times = attempts[-1].end + 1.5, seen.uniform(0, 1 / fps), []
    while t < end:
        times.append(t)
        t += seen.uniform(0.9, 1.1) / fps  # the iPhone is not a metronome
    frames = []
    for t, missing in zip(times, lost(times, loss, burst, seen), strict=True):
        if missing:
            continue
        knee, lean, lift = pose(t)
        b = (TOP - knee) / (TOP - 80)
        points = standing_body(body, knee, lean, 25 * b, lift, "forward", 0.0)
        f = project(points, cam, seen, sigma * WIDTH)
        frames.append(PoseFrame(round(t * 1e6), f.landmarks, f.width, f.height))
    return frames, attempts


def judge(frames: list[PoseFrame], attempts: list[Attempt], move: str, config: dict) -> dict:
    """Run the chain; compare the count, the codes, the tempo and the height to the truth."""
    exercise = "jump_squat" if move == "jump_squat" else "squat"
    cleaner, counter = Cleaner(config, exercise), RepCounter(config)
    extractor, checker = FeatureExtractor(config["visibility_min"]), FormChecker(config, "profil")
    events = []
    for frame in frames:
        event = counter.update(extractor.process(cleaner.update(frame)), exercise)
        if event is not None:
            events.append(event)
    out: dict[str, Any] = {"right": 0, "descent": [], "low": [], "height": []}
    truth = sum(a.counted for a in attempts)
    out["error"] = abs(counter.count - truth) / truth
    for attempt in attempts:
        inside = []
        for event in events:
            angles = [(a, f.t) for f in event.features if (a := counting_angle(f, "knee"))]
            if angles and attempt.start <= min(angles)[1] / 1e6 <= attempt.end:
                inside.append(event)
        if len(inside) != 1:
            continue  # missed, or cut in several pieces: badly judged
        event = inside[0]
        codes = set(event.errors) | set(checker.check(list(event.features), exercise))
        out["right"] += codes == attempt.codes and event.counted == attempt.counted
        if attempt.height_m is not None:
            jump = jump_height(event, config)
            if jump is not None:
                out["height"].append(100 * abs(jump.height_m - attempt.height_m))
        elif (tempo := rep_tempo(event, exercise, config)) is not None:
            out["descent"].append(1000 * abs(tempo.descent_s - attempt.descent_s))
            out["low"].append(abs(tempo.min_angle - attempt.low))
    out["attempts"] = len(attempts)
    return out


def level(job: tuple[str, dict[str, Any], int]) -> dict[str, Any]:
    """Mean of every measure over the series of one movement at one level."""
    move, setting, series = job
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    rows = [judge(*film(move, seed, **setting), move, config) for seed in range(series)]
    errors = [r["error"] for r in rows]
    result = {
        "count_mae": statistics.mean(errors),
        "count_mae_se": statistics.stdev(errors) / math.sqrt(series) if series > 1 else None,
        "count_exact": sum(e == 0 for e in errors) / series,
        "judged_right": sum(r["right"] for r in rows) / sum(r["attempts"] for r in rows),
    }
    for name in ("descent", "low", "height"):
        values = [v for r in rows for v in r[name]]
        result[name] = statistics.mean(values) if values else None
        result[f"{name}_n"] = len(values)
    return result


def sweeps() -> dict[str, list[tuple[float, dict[str, Any]]]]:
    return {
        "fps": [(v, {**NOMINAL, "fps": v}) for v in RATES],
        "loss_random": [(v, {**NOMINAL, "loss": v}) for v in LOSSES],
        "loss_burst": [(v, {**NOMINAL, "loss": v, "burst": True}) for v in LOSSES],
        "noise": [(v, {**NOMINAL, "sigma": v}) for v in SIGMAS],
    }


def limit(values: list[float], results: list[dict[str, Any]], target: float) -> float | None:
    """Last level, going from the easiest, before the count error passes the target."""
    kept = None
    for value, result in zip(values, results, strict=True):
        if result["count_mae"] >= target:
            break
        kept = value
    return kept


def run(series: int = SERIES, workers: int = 6) -> dict[str, Any]:
    jobs, keys = [], []
    for sweep, levels in sweeps().items():
        for value, setting in levels:
            for move in MOVES:
                jobs.append((move, setting, series))
                keys.append((sweep, value, move))
    with Pool(workers) as pool:
        results = pool.map(level, jobs, chunksize=1)
    out: dict[str, Any] = {
        "status": "simulated people, known truth; no threshold tuned here",
        "nominal": NOMINAL,
        "series_per_level": series,
        "target_mae": TARGET_MAE,
        "sweeps": {},
        "limits": {},
    }
    for sweep, levels in sweeps().items():
        values = [v for v, _ in levels]
        out["sweeps"][sweep] = {"levels": values}
        out["limits"][sweep] = {}
        for move in MOVES:
            found = [r for r, k in zip(results, keys, strict=True) if (k[0], k[2]) == (sweep, move)]
            out["sweeps"][sweep][move] = found
            out["limits"][sweep][move] = limit(values, found, TARGET_MAE)
    return out


NAMES = {"squat": "squat normal", "squat_rapide": "squat rapide", "jump_squat": "jump squat"}
COLORS = {"squat": "#1f6fb4", "squat_rapide": "#d97a00", "jump_squat": "#2a9d4a"}


def figure(out: dict[str, Any], path: Path, config: dict[str, Any]) -> None:
    fig, axes = plt.subplots(2, 3, figsize=(13.5, 7.4), sharey="row")
    columns = (
        ("Cadence", "images analysées par seconde", ("fps",), 1),
        ("Images perdues", "part d'images perdues (%)", ("loss_random", "loss_burst"), 100),
        ("Bruit des points", "σ (millièmes de la largeur)", ("noise",), 1000),
    )
    for c, (title, xlabel, names, scale) in enumerate(columns):
        for r, (measure, ylabel) in enumerate(
            (
                ("count_mae", "erreur de comptage (%)"),
                ("judged_right", "répétitions bien jugées (%)"),
            )
        ):
            ax = axes[r][c]
            for name in names:
                sweep = out["sweeps"][name]
                x = [scale * v for v in sweep["levels"]]
                for move in MOVES:
                    y = [100 * m[measure] for m in sweep[move]]
                    burst = name == "loss_burst"
                    label = NAMES[move] if not burst else None
                    ax.plot(
                        x, y, color=COLORS[move], marker="o", ms=4, lw=1.8,
                        ls="--" if burst else "-", label=label,
                    )  # fmt: skip
            if r == 0:
                ax.axhline(100 * TARGET_MAE, color="#c0392b", lw=1, ls=":")
                ax.set_title(title, fontsize=12)
            else:
                ax.set_xlabel(xlabel)
            if c == 0:
                ax.set_ylabel(ylabel)
                ax.invert_xaxis()
                limits = config["performance"]
                for value in (limits["min_form_fps"], limits["min_count_fps"]):
                    ax.axvline(value, color="#666", lw=1, ls="-.")
                if r == 0:
                    ax.text(
                        limits["min_form_fps"] + 0.4, 0.97, "seuils du mode\ndégradé : 9 et 7,5",
                        transform=ax.get_xaxis_transform(), ha="right", va="top", fontsize=8,
                        color="#444",
                    )  # fmt: skip
            ax.grid(alpha=0.25)
    axes[0][0].legend(fontsize=9, loc="center left")
    axes[0][2].text(
        0.98, 100 * TARGET_MAE, "cible du cahier : 10 %", color="#c0392b", fontsize=8,
        transform=axes[0][2].get_yaxis_transform(), ha="right", va="bottom",
    )  # fmt: skip
    axes[1][1].plot([], [], color="#444", label="au hasard")
    axes[1][1].plot([], [], color="#444", ls="--", label="par salves de 0,2 à 0,6 s")
    axes[1][1].legend(fontsize=9, loc="lower left", handles=axes[1][1].lines[-2:])
    fig.suptitle(
        "Enveloppe opérationnelle de la chaîne complète "
        f"({out['series_per_level']} séries simulées par point, vérité connue)",
        fontsize=12,
    )
    fig.tight_layout()
    path.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(path, dpi=150)
    plt.close(fig)


def main() -> int:
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    out = run()
    path = ROOT / "docs" / "results" / "operating_envelope.json"
    path.write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8")
    figure(out, ROOT / "docs" / "figures" / "operating_envelope.png", config)
    for name, sweep in out["sweeps"].items():
        print(f"\n{name}: level | " + " | ".join(MOVES) + "   (count error %, judged right %)")
        for i, value in enumerate(sweep["levels"]):
            cells = []
            for move in MOVES:
                m = sweep[move][i]
                extra = (
                    f"h {m['height'] or float('nan'):.1f} cm"
                    if move == "jump_squat"
                    else f"desc {m['descent'] or float('nan'):.0f} ms, "
                    f"low {m['low'] or float('nan'):.1f}"
                )
                cells.append(f"{100 * m['count_mae']:5.1f} {100 * m['judged_right']:5.1f} {extra}")
            print(f"{value:7} | " + " | ".join(cells))
        print("last level under the target:", out["limits"][name])
    return 0


if __name__ == "__main__":
    sys.exit(main())
