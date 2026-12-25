"""A6: window descriptors, calibrated softmax, held decision, training metrics, export checks."""

import json
from pathlib import Path

import numpy as np
import pytest

from posecoach.core import load_thresholds
from posecoach.features import Features
from posecoach.recognition import DESCRIPTORS, Recognizer, probabilities, window_descriptors
from train.export import check
from train.train_classifier import ece, macro_f1

CONFIG = load_thresholds(Path("config/thresholds.json"))


def feat(t: int, knee: float | None, hip_y: float | None = 2.0) -> Features:
    angles = {"knee_l": knee, "knee_r": knee, "elbow_l": 170.0, "elbow_r": None, "trunk": 5.0}
    measures = {"hip_y": hip_y, "shoulder_y": 1.0, "ankle_y": 4.0, "wrist_shoulder": 1.2}
    return Features(t, angles, {}, measures)


def toy_model(temperature: float = 1.0) -> dict:
    n = len(DESCRIPTORS)
    coef = [[0.0] * n for _ in range(4)]
    coef[0][1] = 2.0  # squat likes a large knee range
    coef[3][1] = -2.0  # rest likes a small one
    return {
        "labels": ["squat", "dips", "jump_squat", "rest"],
        "descriptors": list(DESCRIPTORS),
        "mean": [0.0] * n,
        "scale": [10.0] * n,
        "coef": coef,
        "intercept": [0.0] * 4,
        "temperature": temperature,
        "status": "test",
    }


def test_descriptors_of_a_window():
    window = [feat(k, 170 - 10 * k, 2.0 + 0.1 * k) for k in range(5)]
    d = dict(zip(DESCRIPTORS, window_descriptors(window), strict=True))
    assert d["knee_min"] == 130 and d["knee_range"] == 40
    assert d["elbow_min"] == 170 and d["elbow_range"] == 0  # one elbow: its value
    assert d["hip_y_range"] == pytest.approx(0.4)
    assert d["hip_angle_range"] is None  # never seen


def test_a_signal_seen_on_less_than_half_the_window_is_missing():
    window = [feat(k, 150.0 if k < 2 else None) for k in range(5)]
    assert window_descriptors(window)[0] is None


def test_probabilities_sum_to_one_and_temperature_softens():
    d = [None] * len(DESCRIPTORS)
    d[1] = 40.0
    sharp, soft = probabilities(toy_model(1.0), d), probabilities(toy_model(3.0), d)
    assert sum(sharp.values()) == pytest.approx(1.0)
    assert max(sharp, key=sharp.get) == "squat"
    assert soft["squat"] < sharp["squat"]
    neutral = probabilities(toy_model(), [None] * len(DESCRIPTORS))
    assert all(v == pytest.approx(0.25) for v in neutral.values())


def test_label_is_held_only_after_hold_s():
    r = Recognizer(CONFIG, toy_model())
    step = 100_000
    labels = []
    for k in range(80):
        knee = 175 - 80 * (k % 20 < 10)  # squats: large knee range in every window
        labels.append(r.update(feat(k * step, float(knee))))
    first = labels.index("squat")
    rec = CONFIG["recognition"]
    assert first * step >= (rec["window_s"] + rec["hold_s"]) * 1e6
    assert labels[-1] == "squat"


def test_metrics():
    confusion = np.array([[5, 0], [0, 5]])
    assert macro_f1(confusion) == 1.0
    y = np.array([0, 1, 0, 1])
    overconfident = np.array([[1.0, 0.0], [1.0, 0.0], [1.0, 0.0], [1.0, 0.0]])
    assert ece(overconfident, y) == pytest.approx(0.5)


def test_export_refuses_a_model_the_app_would_misread():
    good = toy_model()
    check(good)
    with pytest.raises(ValueError):
        check({**good, "labels": ["squat", "dips", "rest", "jump_squat"]})
    with pytest.raises(ValueError):
        check({**good, "mean": [0.0] * 3})
    with pytest.raises(ValueError):
        check({**good, "temperature": 0})


def test_exported_model_is_the_trained_one():
    trained = json.loads(Path("models/exercise_classifier.json").read_text())
    shipped = json.loads(Path("app/assets/exercise_classifier.json").read_text())
    assert trained == shipped
    check(shipped)


def test_real_recordings_are_labelled_and_split_by_person(tmp_path):
    import random

    from posecoach.recording import write_recording
    from train.synthetic import person, recording
    from train.train_classifier import frame_labels, has_every_label, real_dataset

    rng = random.Random(3)
    people = {"train": ["s11"], "validation": ["s12"], "test": ["s13"]}
    for (subject,) in people.values():
        p = person(rng)
        for label in ("squat", "dips", "jump_squat", "rest"):
            frames, _ = recording(rng, p, label, "profil")
            context = {
                "subject": subject,
                "exercise": label,
                "view": "profil",
                "source": "mlkit",
                "device": "iPhone",
                "fps": 30,
                "consent": True,
                "width": frames[0].width,
                "height": frames[0].height,
            }
            write_recording(tmp_path / f"rec_{subject}_{label}.csv", frames, context)
    splits = {**people, "external": []}
    data = real_dataset(CONFIG, tmp_path, splits)
    assert data["test"] == []  # frozen people stay out without --include-test
    assert has_every_label(data)
    assert real_dataset(CONFIG, tmp_path, splits, include_test=True)["test"]
    assert not has_every_label({"train": data["train"], "validation": []})

    frames, _ = recording(rng, person(rng), "squat", "profil")
    labels = frame_labels(frames, "squat", 2.0)
    assert labels[0] == labels[-1] == "rest" and "squat" in labels
    assert set(frame_labels(frames, "rest", 2.0)) == {"rest"}
