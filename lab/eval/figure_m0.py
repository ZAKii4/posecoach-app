"""Figure for M0: sharp, blurred and dark versions of a synthetic test image."""

from pathlib import Path

import cv2
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from posecoach.core import load_thresholds
from posecoach.quality import brightness, sharpness

ROOT = Path(__file__).resolve().parents[2]


def main() -> None:
    limits = load_thresholds(ROOT / "config" / "thresholds.json")["quality"]
    rows, cols = np.indices((120, 160))
    sharp = (((rows // 10 + cols // 10) % 2) * 160 + 40).astype(np.uint8)
    images = {
        "nette": sharp,
        "floue": cv2.GaussianBlur(sharp, (15, 15), 0),
        "sombre": (sharp * 0.2).astype(np.uint8),
    }
    figure, axes = plt.subplots(2, 3, figsize=(11, 6))
    for column, (name, image) in enumerate(images.items()):
        light, focus = brightness(image), sharpness(image)
        print(f"{name:7s} brightness={light:7.1f} sharpness={focus:9.1f}")
        axes[0, column].imshow(image, cmap="gray", vmin=0, vmax=255)
        axes[0, column].set_title(f"{name}\nluminosité {light:.0f} · netteté {focus:.0f}")
        axes[0, column].axis("off")
        axes[1, column].hist(image.ravel(), bins=64, range=(0, 255))
        axes[1, column].axvline(limits["brightness_min"], color="red", linestyle="--")
        axes[1, column].set_xlabel("niveau de gris")
    figure.suptitle("M0 sur image synthétique (pointillés : brightness_min)")
    figure.tight_layout()
    figure.savefig(ROOT / "docs" / "figures" / "m0_qualite.png", dpi=150)


if __name__ == "__main__":
    main()
