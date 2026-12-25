"""Figure and table for M3 on a SYNTHETIC signal: raw, moving average, Kalman, One Euro.

Signal: 3 s at rest, then 3 slow oscillations, plus Gaussian noise (fixed seed).
Jitter: standard deviation of the output at rest. Lag: shift that best aligns output and truth.
"""

from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from posecoach.core import load_thresholds
from posecoach.stabilizer import Kalman1D, MovingAverage, OneEuroFilter

ROOT = Path(__file__).resolve().parents[2]
FPS, REST_S, PERIOD_S, NOISE_STD = 30, 3.0, 2.5, 0.02


def lag_ms(output: np.ndarray, truth: np.ndarray, start: int) -> float:
    shifts = range(0, FPS)
    errors = [np.mean((output[start + s :] - truth[start : len(truth) - s]) ** 2) for s in shifts]
    return 1000 * int(np.argmin(errors)) / FPS


def main() -> None:
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    t = np.arange(0, REST_S + 3 * PERIOD_S, 1 / FPS)
    truth = np.where(t < REST_S, 0.0, 0.25 * (1 - np.cos(2 * np.pi * (t - REST_S) / PERIOD_S)))
    raw = truth + np.random.default_rng(0).normal(0, NOISE_STD, len(t))

    average = MovingAverage(**config["moving_average"])
    kalman = Kalman1D(**config["kalman"])
    one_euro = OneEuroFilter(**config["one_euro"])
    outputs = {
        "brut": raw,
        "moyenne": np.array([average.update(v) for v in raw]),
        "Kalman": np.array([kalman.update(v, s) for v, s in zip(raw, t, strict=True)]),
        "One Euro": np.array([one_euro.update(v, s) for v, s in zip(raw, t, strict=True)]),
    }

    rest = (t >= 1.0) & (t < REST_S)
    moving = int(REST_S * FPS)
    print("filtre     tremblement  retard_ms  rmse_mouvement")
    for name, output in outputs.items():
        rmse = np.sqrt(np.mean((output[moving:] - truth[moving:]) ** 2))
        print(
            f"{name:10s} {np.std(output[rest]):11.4f} "
            f"{lag_ms(output, truth, moving):10.0f} {rmse:15.4f}"
        )

    figure, axes = plt.subplots(len(outputs), 1, figsize=(10, 9), sharex=True, sharey=True)
    for axis, (name, output) in zip(axes, outputs.items(), strict=True):
        axis.plot(t, truth, color="black", linestyle="--", label="vérité")
        axis.plot(t, output, label=name)
        axis.legend(loc="upper left")
    axes[-1].set_xlabel("temps (s)")
    figure.suptitle("M3 sur signal SYNTHÉTIQUE (paramètres de départ, non réglés)")
    figure.tight_layout()
    figure.savefig(ROOT / "docs" / "figures" / "m3_filtres_synthetique.png", dpi=150)


if __name__ == "__main__":
    main()
