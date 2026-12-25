"""Synthetic stress test of the rep counter: noise and aberrant frames, no real data.

Run: PYTHONPATH=lab uv run python lab/eval/sim_counting.py
"""

import math
import random
from pathlib import Path

from posecoach.core import load_thresholds
from posecoach.features import Features
from posecoach.reps import RepCounter

ROOT = Path(__file__).resolve().parents[2]
FPS, PERIOD_S, REPS, SEEDS, SIGMA_DEG = 30, 2.0, 10, 200, 3.0


def count(config: dict, depth: float, outlier_rate: float, seed: int) -> int:
    rng = random.Random(seed)
    counter = RepCounter(config)
    period = int(PERIOD_S * FPS)
    for i in range(REPS * period + FPS // 2):
        angle = depth + (175 - depth) * (1 + math.cos(2 * math.pi * i / period)) / 2
        angle += rng.gauss(0, SIGMA_DEG)
        if rng.random() < outlier_rate:
            angle = rng.uniform(40, 180)
        t = int(i * 1_000_000 / FPS)
        counter.update(Features(t, {"knee_l": angle, "knee_r": angle}, {}), "squat")
    return counter.count


def main() -> None:
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    print(f"{SEEDS} seeds, {REPS} reps, noise {SIGMA_DEG} deg. Mean count per setting.")
    print("outliers | median | full squats (true 10) | shallow 120 deg (true 0)")
    for rate in (0.0, 0.005, 0.01, 0.03):
        for window in (1, config["reps"]["median_window"]):
            setting = {**config, "reps": {**config["reps"], "median_window": window}}
            full = sum(count(setting, 85, rate, s) for s in range(SEEDS)) / SEEDS
            shallow = sum(count(setting, 120, rate, s) for s in range(SEEDS)) / SEEDS
            print(f"{rate:8.1%} | {window:6d} | {full:21.2f} | {shallow:.2f}")


if __name__ == "__main__":
    main()
