"""Teaching figures: the real modules on small synthetic signals.

Run: PYTHONPATH=lab uv run python lab/eval/figure_exam.py
"""

import math
from pathlib import Path
from statistics import median

import cv2
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from posecoach.core import load_thresholds
from posecoach.dtw import dtw
from posecoach.features import joint_angle
from posecoach.quality import sharpness
from posecoach.stabilizer import Kalman1D, MovingAverage, OneEuroFilter

ROOT = Path(__file__).resolve().parents[2]
FIGURES = ROOT / "docs" / "figures"
CONFIG = load_thresholds(ROOT / "config" / "thresholds.json")
FPS = 25
RED, BLUE, GREEN, GREY, INK = "#c0392b", "#1f6f8b", "#2e7d4f", "#9a9a9a", "#1a1a1a"
plt.rcParams.update({"font.size": 11, "axes.spines.top": False, "axes.spines.right": False})


def save(figure: plt.Figure, name: str) -> None:
    figure.tight_layout()
    figure.savefig(FIGURES / name, dpi=150, bbox_inches="tight")
    plt.close(figure)


def person() -> np.ndarray:
    """A drawn figure in front of a wall: edges with a known sharpness."""
    image = np.full((200, 200), 205, np.uint8)
    cv2.rectangle(image, (0, 165), (199, 199), 150, -1)
    cv2.circle(image, (100, 42), 17, 60, -1)
    for a, b in (((100, 60), (92, 112)), ((92, 112), (122, 138)), ((122, 138), (104, 178))):
        cv2.line(image, a, b, 60, 15)
    cv2.line(image, (100, 72), (150, 78), 60, 9)
    return image


def image_figure() -> None:
    sharp = person()
    figure, axes = plt.subplots(1, 4, figsize=(13, 3.6))
    for k, (name, image) in enumerate(
        (("nette", sharp), ("floue", cv2.GaussianBlur(sharp, (15, 15), 0)))
    ):
        axes[2 * k].imshow(image, cmap="gray", vmin=0, vmax=255)
        axes[2 * k].set_title(f"Image {name}")
        response = cv2.Laplacian(image, cv2.CV_64F)
        axes[2 * k + 1].imshow(response, cmap="RdBu", vmin=-150, vmax=150)
        axes[2 * k + 1].set_title(f"Laplacien, variance {sharpness(image):.0f}")
        print(f"image {name}: sharpness {sharpness(image):.1f}")
    for axis in axes:
        axis.axis("off")
    save(figure, "exam_laplacien.png")


def geometry_figure() -> None:
    """Same bent leg, pixels against stretched coordinates, then the camera turned."""
    hip, knee, ankle = np.array([240, 250.0]), np.array([300, 380.0]), np.array([250, 510.0])
    figure, axes = plt.subplots(1, 4, figsize=(13, 4))
    size = np.array([480, 640])
    squeezed = [p / size for p in (hip, knee, ankle)]
    for axis, points, title in (
        (axes[0], (hip, knee, ankle), "En pixels : juste"),
        (axes[1], squeezed, "Entre 0 et 1 : faux"),
    ):
        p = np.array(points)
        axis.plot(p[:, 0], p[:, 1], "-o", color=INK, linewidth=5, markersize=9)
        angle = joint_angle(*(tuple(q) for q in points))
        axis.set_title(f"{title}\n{angle:.1f}°", color=GREEN if points[0][0] > 1 else RED)
        axis.set_aspect("equal")
        span = 330 if points[0][0] > 1 else 0.55
        centre = p.mean(axis=0)
        axis.set_xlim(centre[0] - span / 2, centre[0] + span / 2)
        axis.set_ylim(centre[1] + span / 2, centre[1] - span / 2)
        print(f"{title}: {angle:.1f}")
    # A squat at 95 degrees seen from the side, then from a camera turned by 45 degrees.
    shin, thigh, true = 1.0, 1.05, 95.0
    lean = math.radians(20)
    a = np.array([0.0, 0.0])
    k = np.array([math.sin(lean) * shin, -math.cos(lean) * shin])
    back = math.radians(180 - true) - lean
    h = k + thigh * np.array([-math.sin(back), -math.cos(back)])
    for axis, turn in ((axes[2], 0), (axes[3], 45)):
        c = math.cos(math.radians(turn))
        p = np.array([(q[0] * c, q[1]) for q in (h, k, a)])
        angle = joint_angle(*(tuple(q) for q in p))
        axis.plot(p[:, 0], p[:, 1], "-o", color=INK, linewidth=5, markersize=9)
        ok = angle <= CONFIG["squat"]["angle_down"]
        axis.set_title(
            f"Caméra tournée de {turn}°\n{angle:.1f}° : {'compté' if ok else 'refusé'}",
            color=GREEN if ok else RED,
        )
        axis.set_aspect("equal")
        axis.set_xlim(-1.1, 0.9)
        axis.set_ylim(0.15, -1.85)
        print(f"turn {turn}: {angle:.1f}")
    for axis in axes:
        axis.axis("off")
    save(figure, "exam_geometrie.png")


def hip_height(t: float) -> float:
    """Fraction of the image: still for 3 s, then squats of 1 s."""
    if t < 3 or t >= 6:
        return 0.45
    return 0.45 + 0.15 * math.sin(math.pi * (t - 3)) ** 2


def filter_figure() -> None:
    rng = np.random.default_rng(4)
    times = np.arange(0, 6, 1 / FPS)
    truth = np.array([hip_height(t) for t in times])
    noisy = truth + rng.normal(0, CONFIG["uncertainty"]["pixel_noise_norm"], len(times))
    average = MovingAverage(CONFIG["moving_average"]["window"])
    kalman = Kalman1D(CONFIG["kalman"]["process_noise"], CONFIG["kalman"]["measurement_noise"])
    euro = OneEuroFilter(**CONFIG["one_euro"])
    outputs = {
        "Moyenne mobile (5)": (GREY, [average.update(v) for v in noisy]),
        "Kalman": (BLUE, [kalman.update(v, t) for v, t in zip(noisy, times, strict=True)]),
        "One Euro": (RED, [euro.update(v, t) for v, t in zip(noisy, times, strict=True)]),
    }
    figure, axes = plt.subplots(1, 3, figsize=(13, 4.2))
    rest, move = (times > 1) & (times < 2.8), (times > 2.95) & (times < 4.05)
    for axis, window, title in (
        (axes[0], rest, "Au repos : le tremblement"),
        (axes[1], move, "Squat rapide : le retard"),
    ):
        axis.plot(times[window], noisy[window], ".", color="#c9c9c9", label="mesure brute")
        axis.plot(
            times[window], truth[window], "--", color=INK, linewidth=1.4, label="vraie valeur"
        )
        for name, (colour, values) in outputs.items():
            axis.plot(
                times[window], np.array(values)[window], color=colour, linewidth=2, label=name
            )
        axis.set_title(title)
        axis.set_xlabel("temps (s)")
        axis.invert_yaxis()
    axes[0].set_ylabel("hauteur des hanches (fraction de l'image)")
    for name, (_, values) in {"brut": ("", list(noisy)), **outputs}.items():
        v = np.array(values)
        still = v[(times > 1) & (times < 2.9)].std() * 1000
        fast = np.abs(v - truth)[(times >= 3)].mean() * 1000
        print(f"{name:20s} rest std {still:.2f}  moving mean abs error {fast:.2f}  (x 0.001)")
    # Isolated wrong value: mean of 3 against median of 3.
    angles = [140, 137, 134, 131, 175, 125, 122, 119, 116]
    mean3 = [float(np.mean(angles[max(0, i - 2) : i + 1])) for i in range(len(angles))]
    med3 = [median(angles[max(0, i - 2) : i + 1]) for i in range(len(angles))]
    axes[2].plot(angles, "o", color="#8a8a8a", label="mesures")
    axes[2].plot(mean3, color=GREY, linewidth=2, label="moyenne de 3")
    axes[2].plot(med3, color=GREEN, linewidth=2.4, label="médiane de 3")
    axes[2].set_title("Une valeur fausse (175°)")
    axes[2].set_xlabel("numéro de l'image")
    axes[2].set_ylabel("angle du genou (°)")
    axes[2].legend(fontsize=9)
    handles, labels = axes[1].get_legend_handles_labels()
    figure.legend(handles, labels, ncol=5, loc="upper center", bbox_to_anchor=(0.4, 0.0))
    save(figure, "exam_filtres.png")


def hysteresis_figure() -> None:
    rng = np.random.default_rng(1)
    down, margin = CONFIG["squat"]["angle_down"], CONFIG["reps"]["hysteresis_margin"]
    fall, rise = np.linspace(170, 100, 18), np.linspace(100, 170, 18)
    signal = np.concatenate([np.full(8, 170), fall, np.full(30, 100), rise, np.full(8, 170)])
    signal = signal + rng.normal(0, 3, len(signal))

    def entries(exit_margin: float) -> list[int]:
        inside, found = False, []
        for i, angle in enumerate(signal):
            if not inside and angle <= down:
                inside = True
                found.append(i)
            elif inside and angle > down + exit_margin:
                inside = False
        return found

    figure, axes = plt.subplots(1, 2, figsize=(13, 3.8), sharey=True)
    for axis, gap, title in ((axes[0], 0, "Un seul seuil"), (axes[1], margin, "Deux seuils")):
        found = entries(gap)
        axis.plot(np.arange(len(signal)) / FPS, signal, color=INK, linewidth=1.6)
        axis.axhline(down, color=RED, linestyle="--", linewidth=1)
        if gap:
            axis.axhline(down + gap, color=BLUE, linestyle="--", linewidth=1)
        axis.plot(np.array(found) / FPS, signal[found], "v", color=RED, markersize=9)
        axis.set_title(f"{title} : {len(found)} entrée{'s' if len(found) > 1 else ''} en bas")
        axis.set_xlabel("temps (s)")
        print(f"{title}: {len(found)}")
    axes[0].set_ylabel("angle du genou (°)")
    save(figure, "exam_hysteresis.png")


def dtw_figure() -> None:
    def rep(n: int, bottom: float, shift: float) -> list[float]:
        u = np.linspace(0, 1, n)
        phase = np.where(u < shift, u / shift / 2, 0.5 + (u - shift) / (1 - shift) / 2)
        return list(170 - (170 - bottom) * np.sin(math.pi * phase) ** 2)

    a, b = rep(40, 88, 0.5), rep(40, 90, 0.68)
    result = dtw(a, b, 14)
    figure, axes = plt.subplots(1, 2, figsize=(13, 4.2), width_ratios=(1.7, 1))
    for i, j in result.path[::2]:
        axes[0].plot([i, j], [a[i], b[j] - 95], color="#cfcfcf", linewidth=0.9)
    axes[0].plot(a, color=INK, linewidth=2.6)
    axes[0].plot(np.array(b) - 95, color=RED, linewidth=2.6)
    axes[0].text(0, 176, "répétition A", color=INK)
    axes[0].text(0, 81, "répétition B (décalée vers le bas pour la voir)", color=RED)
    axes[0].set_yticks([])
    axes[0].set_xlabel("position dans la répétition")
    cost = np.abs(np.subtract.outer(np.array(a), np.array(b)))
    axes[1].imshow(cost, origin="lower", cmap="Greys")
    path = np.array(result.path)
    axes[1].plot(path[:, 1], path[:, 0], color=RED, linewidth=2.6)
    axes[1].plot([0, 39], [0, 39], "--", color=BLUE, linewidth=1.2)
    axes[1].set_title("Chemin choisi (rouge)")
    axes[1].set_xlabel("répétition B")
    axes[1].set_ylabel("répétition A")
    save(figure, "exam_dtw.png")
    apart = np.mean(np.abs(np.subtract(a, b)))
    print(f"dtw: {apart:.1f} degrees apart point by point, {result.normalized:.1f} once aligned")


if __name__ == "__main__":
    image_figure()
    geometry_figure()
    filter_figure()
    hysteresis_figure()
    dtw_figure()
