"""`make train`: exercise classifier (squat / dips / jump squat / rest), split by person.

Data: the filmed people as soon as data/splits.json has training and validation people whose
recordings cover the 4 labels (real recordings: the first and last `recognition.rest_margin_s`
of an exercise series are "rest", as the protocol asks to stand still; a "rest" recording is
rest throughout). Until then, a SYNTHETIC PROTOTYPE: 12 simulated people
(lab/train/synthetic.py), 8 for training, 2 for validation, 2 for the test.
Real test people are used only with --include-test (final evaluation, after the freeze);
without it the report is on the validation people.
Windows of `recognition.window_s` every `recognition.hop_s`, labelled by the label of at
least 75 % of their frames (mixed windows are left out). Reports macro F1, the confusion
matrix and the expected calibration error (ECE, 10 bins) on the test people, and what the
model says on the real recordings of data/recordings/ (no window-level truth there).

Run: make train   (then make export); final: ... train_classifier.py --include-test
Outputs: models/exercise_classifier.json, docs/results/classifier.json,
docs/figures/classifier_confusion.png.
"""

import json
import random
import sys
from collections import Counter
from pathlib import Path

import matplotlib
import numpy as np
from sklearn.linear_model import LogisticRegression

matplotlib.use("Agg")
import matplotlib.pyplot as plt

from data.splits import RECORDINGS, REGISTRY, split_of
from posecoach.core import load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.recognition import DESCRIPTORS, Recognizer, probabilities, window_descriptors
from posecoach.recording import read_recording
from train.synthetic import LABELS, person, recording

ROOT = Path(__file__).resolve().parents[2]
MODEL = ROOT / "models" / "exercise_classifier.json"
PEOPLE = [f"s{80 + k}" for k in range(12)]
SPLIT = {"train": PEOPLE[:8], "validation": PEOPLE[8:10], "test": PEOPLE[10:]}
PURITY = 0.75
C_GRID = (0.01, 0.1, 1.0, 10.0)
T_GRID = tuple(round(0.5 + 0.1 * k, 1) for k in range(46))


def windows(frames, labels, config) -> list[tuple[list, str]]:
    """(descriptors, label) of every pure window of one recording."""
    r = config["recognition"]
    extractor = FeatureExtractor(config["visibility_min"])
    feats = [extractor.process(f) for f in frames]
    size = round(r["window_s"] * 30)
    hop = round(r["hop_s"] * 30)
    out = []
    for start in range(0, len(feats) - size + 1, hop):
        label, count = Counter(labels[start : start + size]).most_common(1)[0]
        if count >= PURITY * size:
            out.append((window_descriptors(feats[start : start + size]), label))
    return out


def dataset(config: dict, seed: int = 0) -> dict[str, list]:
    rng = random.Random(seed)
    data: dict[str, list] = {name: [] for name in SPLIT}
    for name, people in SPLIT.items():
        for _ in people:
            p = person(rng)
            for label in LABELS:
                for view in ("profil", "face"):
                    data[name] += windows(*recording(rng, p, label, view), config)
    return data


def frame_labels(frames, exercise: str, rest_margin_s: float) -> list[str]:
    """Label of each image of a real recording: still margins at both ends are rest."""
    if exercise == "rest":
        return ["rest"] * len(frames)
    start, end = frames[0].t, frames[-1].t
    margin = rest_margin_s * 1e6
    return ["rest" if f.t - start < margin or end - f.t < margin else exercise for f in frames]


def real_dataset(
    config: dict, folder: Path, splits: dict, include_test: bool = False
) -> dict[str, list]:
    """Windows of the filmed people, by set; frozen test people only with `include_test`."""
    data: dict[str, list] = {"train": [], "validation": [], "test": []}
    margin = config["recognition"]["rest_margin_s"]
    for path in sorted(folder.glob("*.csv")):
        if not path.with_suffix(".json").exists():
            continue
        frames, context = read_recording(path)
        if context["exercise"] not in LABELS or len(frames) < 2:
            continue
        name = split_of(context["subject"], splits)
        if name not in data or (name == "test" and not include_test):
            continue
        data[name] += windows(frames, frame_labels(frames, context["exercise"], margin), config)
    return data


def has_every_label(data: dict[str, list]) -> bool:
    return all({label for _, label in data[k]} == set(LABELS) for k in ("train", "validation"))


def matrix(rows: list) -> tuple[np.ndarray, np.ndarray]:
    x = np.array([[np.nan if v is None else v for v in d] for d, _ in rows], dtype=float)
    y = np.array([LABELS.index(label) for _, label in rows])
    return x, y


def standardize(x: np.ndarray, mean: np.ndarray, scale: np.ndarray) -> np.ndarray:
    z = (x - mean) / scale
    return np.where(np.isnan(z), 0.0, z)


def ece(probs: np.ndarray, y: np.ndarray, bins: int = 10) -> float:
    """Expected calibration error: |accuracy - confidence| averaged over confidence bins."""
    conf, pred = probs.max(axis=1), probs.argmax(axis=1)
    total = 0.0
    for k in range(bins):
        inside = (conf > k / bins) & (conf <= (k + 1) / bins)
        if inside.any():
            total += inside.mean() * abs((pred[inside] == y[inside]).mean() - conf[inside].mean())
    return float(total)


def macro_f1(confusion: np.ndarray) -> float:
    scores = []
    for k in range(len(confusion)):
        tp = confusion[k, k]
        precision = tp / confusion[:, k].sum() if confusion[:, k].sum() else 0.0
        recall = tp / confusion[k].sum() if confusion[k].sum() else 0.0
        scores.append(0 if tp == 0 else 2 * precision * recall / (precision + recall))
    return float(np.mean(scores))


def to_model(fit: LogisticRegression, mean, scale, temperature: float, info: dict) -> dict:
    return {
        "status": "synthetic prototype: retrain on the filmed people (make train)",
        "labels": list(LABELS),
        "descriptors": list(DESCRIPTORS),
        "mean": [float(v) for v in mean],
        "scale": [float(v) for v in scale],
        "coef": [[float(w) for w in row] for row in fit.coef_],
        "intercept": [float(b) for b in fit.intercept_],
        "temperature": temperature,
        "training": info,
    }


def model_probs(model: dict, x: np.ndarray) -> np.ndarray:
    rows = [[None if np.isnan(v) else float(v) for v in r] for r in x]
    return np.array([[probabilities(model, r)[label] for label in LABELS] for r in rows])


def real_check(model: dict, config: dict) -> dict:
    """What the held recognizer says on each real recording (development data only)."""
    out = {}
    for path in sorted((ROOT / "data" / "recordings").glob("*.csv")):
        if not path.with_suffix(".json").exists():
            continue
        frames, context = read_recording(path)
        extractor, recognizer = (
            FeatureExtractor(config["visibility_min"]),
            Recognizer(config, model),
        )
        labels = Counter(recognizer.update(extractor.process(f)) for f in frames)
        out[path.stem] = {
            "exercise": context["exercise"],
            "held_label_share": {str(k): v / len(frames) for k, v in labels.items()},
        }
    return out


def figure(
    confusion: np.ndarray,
    probs: np.ndarray,
    y: np.ndarray,
    out: Path,
    source: str,
    report_on: str = "test",
) -> None:
    fig, (a, b) = plt.subplots(1, 2, figsize=(10, 4.2))
    shares = confusion / confusion.sum(axis=1, keepdims=True)
    a.imshow(shares, cmap="Blues", vmin=0, vmax=1)
    for i in range(len(LABELS)):
        for j in range(len(LABELS)):
            a.text(
                j,
                i,
                f"{confusion[i, j]}",
                ha="center",
                va="center",
                color="white" if shares[i, j] > 0.5 else "black",
                fontsize=9,
            )
    names = ["squat", "dips", "saut", "repos"]
    a.set(
        xticks=range(4),
        yticks=range(4),
        xticklabels=names,
        yticklabels=names,
        xlabel="prédit",
        ylabel="vrai",
        title=f"(a) Confusion (personnes de {report_on})",
    )
    conf, pred = probs.max(axis=1), probs.argmax(axis=1)
    centers, accs = [], []
    for k in range(10):
        inside = (conf > k / 10) & (conf <= (k + 1) / 10)
        if inside.any():
            centers.append(conf[inside].mean())
            accs.append((pred[inside] == y[inside]).mean())
    b.plot([0, 1], [0, 1], ls="--", color="#999")
    b.plot(centers, accs, marker="o", color="#1f6fb4")
    b.set(
        xlabel="confiance annoncée",
        ylabel="taux de bonnes réponses",
        title="(b) Fiabilité (calibration)",
        xlim=(0, 1.02),
        ylim=(0, 1.02),
    )
    fig.suptitle(
        "Classifieur d'exercice — "
        + ("PROTOTYPE SYNTHÉTIQUE" if source == "synthetic" else "personnes filmées"),
        fontsize=10,
    )
    fig.tight_layout()
    fig.savefig(out, dpi=150)


def main(argv: list[str]) -> int:
    include_test = "--include-test" in argv
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    splits = json.loads((ROOT / REGISTRY).read_text(encoding="utf-8"))
    real = real_dataset(config, ROOT / RECORDINGS, splits, include_test)
    if has_every_label(real):
        data, source = real, "real"
        report_on = "test" if include_test else "validation"
        people = {k: splits.get(k, []) for k in ("train", "validation", "test")}
        status = "trained on the filmed people (make train)"
    else:
        print(
            "not enough real data (train and validation people covering the 4 labels): "
            "synthetic prototype"
        )
        data, source, report_on, people = dataset(config), "synthetic", "test", SPLIT
        status = "synthetic prototype: retrain on the filmed people (make train)"
    (xt, yt), (xv, yv) = (matrix(data[k]) for k in ("train", "validation"))
    xs, ys = matrix(data[report_on])
    mean, scale = np.nanmean(xt, axis=0), np.nanstd(xt, axis=0)
    scale[scale == 0] = 1.0
    zt, zv = standardize(xt, mean, scale), standardize(xv, mean, scale)
    best = None
    for c in C_GRID:
        fit = LogisticRegression(C=c, max_iter=5000).fit(zt, yt)
        score = (fit.predict(zv) == yv).mean()
        if best is None or score > best[0]:
            best = (score, c, fit)
    _, c, fit = best
    nll = {}
    for t in T_GRID:
        p = model_probs(to_model(fit, mean, scale, t, {}), xv)
        nll[t] = -np.log(np.clip(p[np.arange(len(yv)), yv], 1e-12, 1)).mean()
    temperature = min(nll, key=nll.get)
    info = {
        "source": source,
        "reported_on": report_on,
        "people": people,
        "windows": {k: len(v) for k, v in data.items()},
        "l2_C": c,
        "temperature_grid": [T_GRID[0], T_GRID[-1]],
    }
    model = {**to_model(fit, mean, scale, temperature, info), "status": status}
    probs = model_probs(model, xs)
    pred = probs.argmax(axis=1)
    confusion = np.zeros((4, 4), dtype=int)
    for t, p in zip(ys, pred, strict=True):
        confusion[t, p] += 1
    raw = model_probs({**model, "temperature": 1.0}, xs)
    result = {
        "status": model["status"],
        "windows": info["windows"],
        "l2_C": c,
        "temperature": temperature,
        "test_accuracy": float((pred == ys).mean()),
        "test_macro_f1": macro_f1(confusion),
        "test_ece_raw": ece(raw, ys),
        "test_ece_calibrated": ece(probs, ys),
        "confusion": {"labels": list(LABELS), "rows_true": confusion.tolist()},
        "weights": {
            label: dict(zip(DESCRIPTORS, row, strict=True))
            for label, row in zip(LABELS, model["coef"], strict=True)
        },
        "real_recordings": real_check(model, config),
    }
    MODEL.parent.mkdir(exist_ok=True)
    MODEL.write_text(json.dumps(model, indent=1) + "\n")
    (ROOT / "docs" / "results" / "classifier.json").write_text(json.dumps(result, indent=1) + "\n")
    figure(
        confusion,
        probs,
        ys,
        ROOT / "docs" / "figures" / "classifier_confusion.png",
        source,
        report_on,
    )
    print(f"windows {info['windows']}  C={c}  T={temperature}")
    print(
        f"{report_on} ({source} people {people[report_on]}): "
        f"accuracy {result['test_accuracy']:.3f}, "
        f"macro F1 {result['test_macro_f1']:.3f}, ECE {result['test_ece_raw']:.3f} -> "
        f"{result['test_ece_calibrated']:.3f} after temperature"
    )
    print("confusion (rows = truth):", LABELS)
    for label, row in zip(LABELS, confusion, strict=True):
        print(f"  {label:10s} {row.tolist()}")
    for name, r in result["real_recordings"].items():
        share = ", ".join(f"{k} {100 * v:.0f} %" for k, v in r["held_label_share"].items())
        print(f"real {name} ({r['exercise']}): {share}")
    print(f"{MODEL.relative_to(ROOT)} written")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
