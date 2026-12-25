"""`make export`: check the trained classifier and copy it into the app's assets.

Refuses a model whose labels or descriptors differ from the code (lab/posecoach/recognition.py,
lab/train/synthetic.py) or whose arrays have the wrong sizes: the app would silently misread it.
Run: make export
"""

import json
import math
import sys
from pathlib import Path

from posecoach.recognition import DESCRIPTORS
from train.synthetic import LABELS

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "models" / "exercise_classifier.json"
TARGET = ROOT / "app" / "assets" / "exercise_classifier.json"


def check(model: dict) -> None:
    """Raise ValueError if the model cannot be read by the app as it is."""
    if model.get("labels") != list(LABELS):
        raise ValueError(f"labels {model.get('labels')} != {list(LABELS)}")
    if model.get("descriptors") != list(DESCRIPTORS):
        raise ValueError("descriptors differ from posecoach.recognition.DESCRIPTORS")
    n, k = len(DESCRIPTORS), len(LABELS)
    sizes = {
        "mean": len(model["mean"]),
        "scale": len(model["scale"]),
        "intercept": len(model["intercept"]),
        "coef": len(model["coef"]),
    }
    if sizes != {"mean": n, "scale": n, "intercept": k, "coef": k}:
        raise ValueError(f"wrong sizes {sizes}")
    if any(len(row) != n for row in model["coef"]):
        raise ValueError("a coefficient row has the wrong size")
    numbers = [*model["mean"], *model["scale"], *model["intercept"], model["temperature"]]
    numbers += [w for row in model["coef"] for w in row]
    if not all(isinstance(v, int | float) and math.isfinite(v) for v in numbers):
        raise ValueError("non-finite number in the model")
    if min(model["scale"]) <= 0 or model["temperature"] <= 0:
        raise ValueError("scale and temperature must be positive")


def main() -> int:
    if not SOURCE.exists():
        print("no model: run `make train` first", file=sys.stderr)
        return 1
    model = json.loads(SOURCE.read_text(encoding="utf-8"))
    check(model)
    TARGET.write_text(json.dumps(model, indent=1) + "\n", encoding="utf-8")
    print(f"{TARGET.relative_to(ROOT)} written ({model['status']})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
