"""Write the inputs and Python outputs that the Dart tests replay.

Usage: PYTHONPATH=lab uv run python lab/eval/make_parity_fixtures.py
The skeletons are synthetic (seeded noise and hidden points): no dataset, no person.
"""

import json
import math
import random
from pathlib import Path

from posecoach.biomech import base_ratio, centre_of_mass, tilt_deg
from posecoach.chair_stand import ChairStandTest
from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.fall import FallDetector
from posecoach.features import FeatureExtractor, Features
from posecoach.form import FormChecker
from posecoach.ghost import GhostSample, normalize, pick, place
from posecoach.jump_height import jump_height
from posecoach.mobility import deepest
from posecoach.quality import (
    JOINTS,
    brightness,
    framing,
    framing_ok,
    sharpness,
    subject_ratio,
    to_gray,
)
from posecoach.rep_quality import RepQualityMonitor
from posecoach.reps import RepCounter, RepState
from posecoach.score import rep_score
from posecoach.stabilizer import METHODS, Stabilizer
from posecoach.tempo import rep_tempo
from posecoach.trajectory import rep_paths
from posecoach.view import ViewDetector, view_ratio

OUT = Path("app/test/fixtures/parity.json")
WIDTH, HEIGHT = 480, 640
STEP = 100_000


KEY = (11, 23, 25, 27)  # points whose smoothed position is compared with Dart


def figure(knee: float, lean: float, lift: float = 0.0, x: float = 240.0) -> dict:
    """Stick figure in pixels, legs of 100 px, torso of 120 px."""
    points = {}
    for side, offset in enumerate((-25.0, 25.0)):
        ankle = (x + offset, 560.0 - lift)
        knee_point = (ankle[0] + offset * 0.2, ankle[1] - 100)
        bend = math.radians(knee)
        hip = (knee_point[0] + 100 * math.sin(bend), knee_point[1] + 100 * math.cos(bend))
        slope = math.radians(lean)
        shoulder = (hip[0] - 120 * math.sin(slope), hip[1] - 120 * math.cos(slope))
        elbow = (shoulder[0] + 10, shoulder[1] + 60)
        wrist = (elbow[0] + 60 * math.sin(bend), elbow[1] - 60 * math.cos(bend))
        for index, point in zip(
            (11, 13, 15, 23, 25, 27), (shoulder, elbow, wrist, hip, knee_point, ankle), strict=True
        ):
            points[index + side] = point
    return points


def lying(x: float) -> dict:
    points = {}
    for side in (0, 1):
        for index, dx in ((11, -120), (23, 0), (25, 80), (27, 160)):
            points[index + side] = (x + dx, 540.0 + 8 * side)
    return points


def scripts() -> dict:
    def cycle(low: float, lean: float) -> list:
        down = [low + (175 - low) * k / 5 for k in range(5, -1, -1)]
        return [figure(a, lean * (175 - a) / (175 - low)) for a in down + down[::-1]]

    stand = [figure(175, 0)] * 6
    jump = cycle(90, 30) + [figure(178, 0, lift=40)] * 4 + cycle(120, 10) + stand
    fall = stand + [figure(150, 40, lift=-60), lying(200)] + [lying(200)] * 70
    return {
        "squat": stand + cycle(85, 60) + stand + cycle(125, 20) + stand + cycle(90, 30) + stand,
        "dips": stand + cycle(80, 10) + stand + cycle(130, 10) + stand,
        "jump_squat": stand + jump + jump,
        "fall_still": fall,
        "fall_lost": fall[:10] + [None] * 120,
        "fall_recovered": fall[:20] + stand,
        "fall_hidden": stand[:10] + [None] * 10 + [lying(200)] * 70,
    }


def to_rows(script: list, seed: int) -> list:
    """Each image: its time and 33 x [x, y, v], rounded; [] when no pose was found."""
    random.seed(seed)
    rows = []
    for i, figure_points in enumerate(script):
        points = []
        if figure_points is not None:
            hidden = random.choice([None] * 12 + [11, 23, 25, 27])
            for index in range(33):
                if index not in figure_points:
                    points.append([0.0, 0.0, 0.0])
                    continue
                px, py = (c + random.gauss(0, 1.5) for c in figure_points[index])
                visibility = 0.2 if index == hidden else 0.9
                points.append([round(px / WIDTH, 6), round(py / HEIGHT, 6), visibility])
        rows.append([i * STEP, points])
    return rows


def expected(name: str, rows: list, thresholds: dict) -> dict:
    extractor = FeatureExtractor(thresholds["visibility_min"])
    counter, detector = RepCounter(thresholds), FallDetector(thresholds)
    exercise = "squat" if name.startswith("fall") else name
    checkers = {view: FormChecker(thresholds, view) for view in ("face", "profil")}
    stabilizers = {}
    for method in METHODS:  # A1: every filter, not only the active one
        config = json.loads(json.dumps(thresholds))
        config["stabilizer"]["method"] = method
        stabilizers[method] = Stabilizer(config)
    viewer = ViewDetector(thresholds)
    out = {"features": [], "reps": [], "fall": [], "stabilized": [], "view": []}
    for t, points in rows:
        if not points:
            out["features"].append(None)
            out["stabilized"].append(None)
            out["view"].append(None)
            out["fall"].append(detector.tick(t).value)
            continue
        landmarks = tuple(Landmark(x, y, 0.0, v) for x, y, v in points)
        frame = PoseFrame(t, landmarks, WIDTH, HEIGHT)
        ratio = view_ratio(frame, thresholds["visibility_min"])
        out["view"].append([None if ratio is None else round(ratio, 9), viewer.update(frame)])
        smoothed = {m: s.update(frame) for m, s in stabilizers.items()}
        out["stabilized"].append(
            {
                m: [[round(f.landmarks[i].x, 9), round(f.landmarks[i].y, 9)] for i in KEY]
                for m, f in smoothed.items()
            }
        )
        # A1: the app session smooths the coached exercises with the active filter.
        active = stabilizers[thresholds["stabilizer"]["method"]]
        features = extractor.process(
            smoothed[active.method] if active.applies_to(exercise) else frame
        )
        out["features"].append(
            {
                "angles": features.angles,
                "velocities": features.velocities,
                "measures": features.measures,
            }
        )
        out["fall"].append(detector.process(frame).value)
        event = counter.update(features, exercise)
        if event:
            jump = jump_height(event, thresholds) if exercise == "jump_squat" else None
            tempo = rep_tempo(event, exercise, thresholds)
            paths = rep_paths(event)
            mobility = deepest(event.features)
            out["reps"].append(
                {
                    "mobility": None
                    if mobility is None
                    else [
                        None if v is None else round(v, 9)
                        for v in (mobility.knee, mobility.shin, mobility.trunk)
                    ],
                    "paths": {
                        name: None
                        if path is None
                        else [
                            round(path.horizontal, 9),
                            round(path.vertical, 9),
                            None if path.ratio is None else round(path.ratio, 9),
                            len(path.points),
                        ]
                        for name, path in (("shoulder", paths.shoulder), ("hip", paths.hip))
                    },
                    "tempo": None
                    if tempo is None
                    else [
                        round(v, 9)
                        for v in (
                            tempo.descent_s,
                            tempo.bottom_s,
                            tempo.ascent_s,
                            tempo.min_angle,
                            tempo.range_deg,
                        )
                    ],
                    "jump": None
                    if jump is None
                    else {"flight_s": round(jump.flight_s, 9), "height_m": round(jump.height_m, 9)},
                    "index": event.index,
                    "start_t": event.start_t,
                    "end_t": event.end_t,
                    "counted": event.counted,
                    "errors": list(event.errors),
                    "form": {
                        view: checker.check(list(event.features), exercise)
                        for view, checker in checkers.items()
                    },
                }
            )
    return out


def quality_cases(thresholds: dict) -> list:
    """Curves of different lengths and depths, scored one after the other (V3)."""
    cases = []
    for k, (depth, samples) in enumerate(
        [(90, 30), (92, 34), (88, 28), (130, 31), (95, 36), (60, 25)]
    ):
        values = [
            170 - (170 - depth) * math.sin(math.pi * i / (samples - 1)) + (k % 3) * math.sin(i)
            for i in range(samples)
        ]
        cases.append(values)
    monitor = RepQualityMonitor(thresholds)
    out = []
    for values in cases:
        result = monitor.update_curve(values)
        out.append(
            {
                "curve": [round(v, 9) for v in values],
                "score": None if result is None else round(result.score, 9),
                "distance": None if result is None else round(result.distance, 9),
            }
        )
    return out


def ghost_cases(rows: list, thresholds: dict) -> dict:
    """Normalization of some squat images, placement on another person, and phase picks (V4)."""
    normalized = []
    for t, points in rows[:: max(1, len(rows) // 6)][:6]:
        if not points:
            continue
        frame = PoseFrame(t, tuple(Landmark(x, y, 0.0, v) for x, y, v in points), WIDTH, HEIGHT)
        result = normalize(frame, thresholds["visibility_min"])
        if result is None:
            normalized.append(None)
            continue
        placed = place(result.points, (123.0, 234.0), 77.0)
        normalized.append(
            {
                "origin": [round(v, 9) for v in result.origin],
                "scale": round(result.scale, 9),
                "points": [
                    None if p is None else [round(p[0], 9), round(p[1], 9)] for p in result.points
                ],
                "placed": [None if p is None else [round(p[0], 6), round(p[1], 6)] for p in placed],
                "t": t,
            }
        )
    angles = [170, 150, 120, 100, 120, 150, 170]
    samples = [GhostSample(a, [(float(i), 0.0)]) for i, a in enumerate(angles)]
    picks = []
    for state in (RepState.UP, RepState.DESCENDING, RepState.BOTTOM, RepState.ASCENDING):
        for angle in (95.0, 121.0, 140.0, 168.0):
            marker = pick(samples, angle, state)
            picks.append({"state": state.value, "angle": angle, "marker": int(marker[0][0])})
    return {"normalized": normalized, "picks": picks}


def image_cases(rows: list, thresholds: dict) -> dict:
    """M0 / V5: a random BGRA image with padded rows, and framing of some squat images."""
    import numpy as np

    rng = np.random.default_rng(5)
    height, width, pad = 17, 23, 12
    bgr = rng.integers(0, 256, (height, width, 3), dtype=np.uint8)
    # A sharp square, so the Laplacian sees real edges as well as noise.
    bgr[5:12, 6:15] = (250, 250, 250)
    gray = to_gray(bgr)
    rows_bytes = []
    for y in range(height):
        row = []
        for x in range(width):
            b, g, r = (int(v) for v in bgr[y, x])
            row += [b, g, r, 255]
        rows_bytes += row + [7] * pad  # padding bytes that must be ignored
    limits = thresholds["quality"]
    framing = []
    for t, points in rows[:: max(1, len(rows) // 5)][:5]:
        if points:
            landmarks = [Landmark(x, y, 0.0, v) for x, y, v in points]
            framing.append(
                {
                    "t": t,
                    "ok": framing_ok(
                        landmarks, thresholds["visibility_min"], limits["framing_margin"]
                    ),
                }
            )
    subject = []
    for box in ((0.2, 0.25, 0.7, 0.75), (0.0, 0.0, 1.0, 1.0), (0.31, 0.12, 0.33, 0.9)):
        points = {11: box[:2], 28: box[2:]}
        lms = [
            Landmark(*points[i], 0.0, 0.9) if i in points else Landmark(0.5, 0.5, 0.0, 0.1)
            for i in range(33)
        ]
        ratio = subject_ratio(gray, lms, thresholds["visibility_min"])
        subject.append({"box": list(box), "ratio": None if ratio is None else round(ratio, 12)})
    return {
        "subject": subject,
        "width": width,
        "height": height,
        "bytes_per_row": width * 4 + pad,
        "bgra": rows_bytes,
        "gray": gray.ravel().tolist(),
        "brightness": round(brightness(gray), 9),
        "sharpness": round(sharpness(gray), 9),
        "framing": framing,
    }


def framing_cases(thresholds: dict) -> list:
    """M10: standing points with some joints hidden or outside, for each exercise and view."""
    heights = {"shoulder": 0.2, "elbow": 0.35, "wrist": 0.45, "hip": 0.5, "knee": 0.7, "ankle": 0.9}
    changes = {
        "whole": {},
        "far_side_hidden": {(name, 1): (0.5, y, 0.1) for name, y in heights.items()},
        "feet_out": {("ankle", s): (0.5, 1.05, 0.9) for s in (0, 1)},
        "feet_hidden": {("ankle", s): (0.5, 0.9, 0.2) for s in (0, 1)},
        "wrists_hidden": {("wrist", s): (0.5, 0.45, 0.2) for s in (0, 1)},
        "too_far_left": {(name, s): (0.01, y, 0.9) for name, y in heights.items() for s in (0, 1)},
        "head_side_out": {("shoulder", 0): (0.5, 0.0, 0.9), ("knee", 1): (0.99, 0.7, 0.9)},
        "on_the_margin": {("ankle", s): (0.5, 0.98, 0.5) for s in (0, 1)},
    }
    cases = []
    for name, change in changes.items():
        points = [(0.5, 0.5, 0.9)] * 33
        for joint, y in heights.items():
            for side in (0, 1):
                points[JOINTS[joint] + side] = change.get((joint, side), (0.5, y, 0.9))
        landmarks = [Landmark(x, y, 0.0, v) for x, y, v in points]
        for exercise in ("squat", "dips", "jump_squat", "rest"):
            for view in ("profil", "face"):
                r = framing(landmarks, exercise, view, thresholds)
                cases.append(
                    {
                        "name": name,
                        "exercise": exercise,
                        "view": view,
                        "points": [list(p) for p in points],
                        "missing": None if r is None else list(r.missing),
                        "off_centre": None if r is None else r.off_centre,
                    }
                )
    return cases


def chair_stand_cases(thresholds: dict) -> list:
    """Knee and wrist series at 10 images/s (F9): stands, time out, arms, hidden knees."""
    rng = random.Random(7)
    cases = []
    for stands, wrist, noise in ((3, 0.3, 0.0), (18, 0.3, 4.0), (4, 0.9, 2.0), (16, 0.4, 6.0)):
        one = [90 + 80 * k / 10 for k in range(10)] + [170 - 80 * k / 10 for k in range(10)]
        knees = [90.0] * 10 + one * stands + [90.0] * 5
        rows = []
        for i, knee in enumerate(knees):
            hidden = rng.random() < 0.05
            value = None if hidden else round(knee + rng.uniform(-noise, noise), 6)
            rows.append([i * STEP, value, round(wrist + rng.uniform(-0.05, 0.05), 6)])
        test = ChairStandTest(thresholds)
        for t, knee, wrist_gap in rows:
            angles = {} if knee is None else {"knee_l": knee, "knee_r": knee}
            test.update(Features(t, angles, {}, {"wrist_shoulder": wrist_gap}))
        test.finish()
        r = test.result()
        cases.append(
            {"rows": rows, "stands": r.stands, "arms_used": r.arms_used, "elapsed_s": r.elapsed_s}
        )
    return cases


def biomech_cases(thresholds: dict) -> list:
    """Full 33-point skeletons, jittered, sometimes with a hidden point (A5)."""
    rng = random.Random(11)
    cases = []
    for k in range(40):
        points = []
        for i in range(33):
            x = 0.5 + 0.08 * math.sin(i * 1.7 + k) + rng.gauss(0, 0.01)
            y = 0.05 + 0.9 * i / 32 + rng.gauss(0, 0.01)
            v = 0.2 if rng.random() < 0.03 else 0.9
            points.append([round(x, 6), round(y, 6), v])
        frame = PoseFrame(0, tuple(Landmark(x, y, 0.0, v) for x, y, v in points), WIDTH, HEIGHT)
        com = centre_of_mass(frame, thresholds)
        vmin = thresholds["visibility_min"]
        ratio = None if com is None else base_ratio(frame, com, vmin)
        pelvis, shoulders = tilt_deg(frame, 23, 24, vmin), tilt_deg(frame, 11, 12, vmin)
        cases.append(
            {
                "points": points,
                "com": None if com is None else [round(com[0], 9), round(com[1], 9)],
                "base_ratio": None if ratio is None else round(ratio, 9),
                "pelvis": None if pelvis is None else round(pelvis, 9),
                "shoulders": None if shoulders is None else round(shoulders, 9),
            }
        )
    return cases


def score_cases(thresholds: dict) -> list:
    """Random inputs of the composite score, missing parts included (A5)."""
    rng = random.Random(12)

    def maybe(value: float) -> float | None:
        return None if rng.random() < 0.2 else value

    cases = []
    for _ in range(60):
        args = {
            "exercise": rng.choice(["squat", "dips", "jump_squat"]),
            "min_angle": maybe(round(rng.uniform(50, 175), 6)),
            "errors": None if rng.random() < 0.1 else rng.randint(0, 3),
            "descent_s": maybe(round(rng.uniform(0.2, 2.5), 6)),
            "regularity": maybe(round(rng.uniform(0, 100), 6)),
            "knee_diff": maybe(round(rng.uniform(0, 30), 6)),
            "view": rng.choice(["face", "profil"]),
        }
        r = rep_score(thresholds, **args)
        cases.append(
            {
                "args": args,
                "parts": [None if v is None else round(v, 9) for v in r.parts().values()],
                "total": None if r.total is None else round(r.total, 9),
            }
        )
    return cases


def analysis_cases(frames: list, thresholds: dict) -> dict:
    """E4: speed, path, alignment and shift of two halves of a series (no repetition cut)."""
    from posecoach.rep_analysis import align, analyse, compare

    def poses(rows: list) -> list[PoseFrame]:
        return [
            PoseFrame(t, tuple(Landmark(x, y, 0.0, v) for x, y, v in points), WIDTH, HEIGHT)
            for t, points in rows
            if points
        ]

    def rounded(values: list) -> list:
        return [None if v is None else round(v, 9) for v in values]

    def points(values: list) -> list:
        return [None if p is None else [round(p[0], 9), round(p[1], 9)] for p in values]

    middle = len(frames) // 2
    cuts = [(0, middle), (middle, len(frames))]
    out: dict = {"cuts": [list(c) for c in cuts], "exercises": {}}
    for exercise in ("squat", "dips"):
        a, b = (analyse(poses(frames[i:j]), exercise, thresholds) for i, j in cuts)
        pairs = align(a, b)
        shifts, widest = compare(a, b, pairs)
        out["exercises"][exercise] = {
            "profiles": [
                {
                    "angles": rounded(p.angles),
                    "speeds": rounded(p.speeds),
                    "path": points(p.path),
                    "marks": [p.bottom, p.fastest_down, p.fastest_up],
                }
                for p in (a, b)
            ],
            "pairs": pairs,
            "shifts": points(shifts),
            "widest": widest,
        }
    return out


def build() -> dict:
    thresholds = load_thresholds(Path("config/thresholds.json"))
    scenarios = {}
    for seed, (name, script) in enumerate(scripts().items()):
        rows = to_rows(script, seed)
        scenarios[name] = {"frames": rows, "expected": expected(name, rows, thresholds)}
    return {
        "width": WIDTH,
        "height": HEIGHT,
        "scenarios": scenarios,
        "rep_quality": quality_cases(thresholds),
        "ghost": ghost_cases(scenarios["squat"]["frames"], thresholds),
        "image": image_cases(scenarios["squat"]["frames"], thresholds),
        "framing": framing_cases(thresholds),
        "analysis": analysis_cases(scenarios["squat"]["frames"], thresholds),
        "chair_stand": chair_stand_cases(thresholds),
        "biomech": biomech_cases(thresholds),
        "score": score_cases(thresholds),
    }


RECOGNITION_OUT = Path("app/test/fixtures/recognition.json")


def recognition_cases(thresholds: dict) -> dict:
    """A6: two short synthetic recordings and what the recognizer says at every image."""
    from posecoach.recognition import Recognizer, window_descriptors
    from train.synthetic import person, recording

    model = json.loads(Path("models/exercise_classifier.json").read_text(encoding="utf-8"))
    rng = random.Random(21)
    p = person(rng)
    cases = []
    for label, view in (("squat", "profil"), ("dips", "face"), ("jump_squat", "profil")):
        frames, _ = recording(rng, p, label, view)
        frames = frames[:240]
        extractor = FeatureExtractor(thresholds["visibility_min"])
        recognizer = Recognizer(thresholds, model)
        feats, steps = [], []
        for f in frames:
            features = extractor.process(f)
            feats.append(features)
            held = recognizer.update(features)
            probs = recognizer.probabilities
            steps.append(
                {
                    "label": held,
                    "probs": None
                    if probs is None
                    else [round(probs[k], 12) for k in model["labels"]],
                }
            )
        descriptors = window_descriptors(feats[-60:])
        cases.append(
            {
                "width": frames[0].width,
                "height": frames[0].height,
                "frames": [[f.t, [[p.x, p.y, p.v] for p in f.landmarks]] for f in frames],
                "steps": steps,
                "last_window": [None if d is None else round(d, 9) for d in descriptors],
            }
        )
    return {"model": model, "cases": cases}


GUARD_OUT = Path("app/test/fixtures/guard.json")


def guard_cases(thresholds: dict) -> dict:
    """D1: corrupted smooth clips (swaps and spikes) and what the guard outputs at every image."""
    from eval.guard_benchmark import corrupt, smooth_clip, torso_px
    from posecoach.guard import SkeletonGuard

    cases = []
    for seed, view in ((7, "face"), (8, "profil"), (9, "face")):
        rng = random.Random(seed)
        clean = smooth_clip(rng, view, seconds=8.0)
        bad, _, _ = corrupt(rng, clean, sorted(torso_px(f) for f in clean)[len(clean) // 2])
        guard = SkeletonGuard(thresholds)
        steps = []
        for f in bad:
            out, report = guard.update(f)
            steps.append(
                {
                    "swapped": report.swapped,
                    "rejected": report.rejected,
                    "points": [[round(p.x, 9), round(p.y, 9), p.v] for p in out.landmarks],
                }
            )
        cases.append(
            {
                "width": bad[0].width,
                "height": bad[0].height,
                "frames": [[f.t, [[p.x, p.y, p.v] for p in f.landmarks]] for f in bad],
                "steps": steps,
            }
        )
    return {"cases": cases}


CV_MODULES_OUT = Path("app/test/fixtures/cv_modules.json")


def _body(rng: random.Random, hands_up: bool, hide: tuple[int, ...] = ()) -> list[list[float]]:
    """33 points (x, y, v) of a person standing in a 720 x 1280 image, wrists up or down."""
    pts = [[0.0, 0.0, 0.0] for _ in range(33)]
    base = {
        0: (0.50, 0.20),
        7: (0.53, 0.21),
        8: (0.47, 0.21),
        11: (0.56, 0.30),
        12: (0.44, 0.30),
        23: (0.54, 0.55),
        24: (0.46, 0.55),
        13: (0.60, 0.40),
        14: (0.40, 0.40),
    }
    base[15], base[16] = ((0.58, 0.08), (0.42, 0.08)) if hands_up else ((0.60, 0.50), (0.40, 0.50))
    for i, (x, y) in base.items():
        pts[i] = [x + rng.gauss(0, 0.004), y + rng.gauss(0, 0.004), rng.uniform(0.6, 1.0)]
    for i in hide:
        pts[i][2] = 0.1
    return pts


def cv_module_cases(thresholds: dict) -> dict:
    """R2 gesture, D3 uncertainty and D6 anomaly: inputs and Python outputs."""
    from posecoach.anomaly import AnomalyDetector
    from posecoach.gesture import HandsUpDetector
    from posecoach.uncertainty import angle_uncertainty_deg

    rng = random.Random(42)
    width, height = 720, 1280
    # Gesture: down, up 2 s (fires), a gap, up with a hidden wrist, up again after cooldown.
    script = [
        ("down", 15),
        ("up", 60),
        ("gap", 0),
        ("up", 10),
        ("hidden", 10),
        ("down", 20),
        ("up", 90),
        ("none", 5),
        ("up", 60),
    ]
    gesture_frames, t = [], 0
    for kind, n in script:
        if kind == "gap":
            t += 800_000
            continue
        for _ in range(n):
            t += 33_333
            if kind == "none":
                gesture_frames.append([t, None])
            else:
                hide = (16,) if kind == "hidden" else ()
                gesture_frames.append([t, _body(rng, kind != "down", hide)])
    detector = HandsUpDetector(thresholds)
    gesture_steps = []
    for t, pts in gesture_frames:
        frame = (
            None
            if pts is None
            else PoseFrame(t, tuple(Landmark(x, y, 0.0, v) for x, y, v in pts), width, height)
        )
        u = detector.update(frame, t)
        gesture_steps.append([u.active, round(u.progress, 12), u.triggered])

    # Uncertainty: random triangles, some hidden, one degenerate.
    uncertainty = []
    for k in range(120):
        pts = [
            [rng.uniform(0.1, 0.9), rng.uniform(0.1, 0.9), rng.uniform(0.45, 1.0)] for _ in range(3)
        ]
        if k == 7:
            pts[0] = list(pts[1])
        landmarks = [Landmark(0.0, 0.0, 0.0, 0.0)] * 33
        for idx, (x, y, v) in zip((23, 25, 27), pts, strict=True):
            landmarks[idx] = Landmark(x, y, 0.0, v)
        frame = PoseFrame(0, tuple(landmarks), width, height)
        sigma = angle_uncertainty_deg(frame, 23, 25, 27, thresholds)
        uncertainty.append({"points": pts, "sigma": None if sigma is None else round(sigma, 12)})

    # Anomaly: a session of repetitions with a few odd ones and a non-learning call.
    reps = []
    for k in range(25):
        r, d, a = rng.gauss(110, 4), rng.gauss(1.0, 0.08), rng.gauss(1.1, 0.08)
        if k in (6, 13):
            d *= 0.45
        if k == 19:
            r -= 35
        reps.append([r, d, a, k != 21])
    reps.insert(4, [float("nan"), 1.0, 1.0, True])
    detector = AnomalyDetector(thresholds)
    anomaly = []
    for r, d, a, learn in reps:
        res = detector.update(r, d, a, learn=learn)
        anomaly.append(None if res is None else [round(res.distance, 12), res.atypical, res.driver])
    # Fatigue (D4 band cut): noisy repetitions with a still pause at the bottom.
    from posecoach.fatigue import ascent_speed
    from posecoach.features import Features
    from posecoach.reps import RepEvent

    band = float(thresholds["tempo"]["bottom_band_deg"])
    fatigue = []
    for k in range(30):
        samples, t = [], 0
        low, up_s = rng.uniform(70, 110), rng.uniform(0.4, 1.2)
        for i in range(25):
            samples.append((t, 170 - (170 - low) * (1 - math.cos(math.pi * i / 24)) / 2))
            t += 40_000
        for _ in range(rng.randint(0, 8)):
            samples.append((t, low + rng.uniform(-1.5, 1.5)))
            t += 40_000
        n = max(2, round(up_s * 25))
        for i in range(n + 1):
            samples.append((t, low + (170 - low) * (1 - math.cos(math.pi * i / n)) / 2))
            t += 40_000 + rng.randint(-4000, 4000)
        angles = [a + rng.gauss(0, 1.0) if k % 3 else a for _, a in samples]
        times = [ts for ts, _ in samples]
        feats = tuple(
            Features(ts, {"knee_l": a, "knee_r": a}, {})
            for ts, a in zip(times, angles, strict=True)
        )
        speed = ascent_speed(RepEvent(1, 0, t, True, (), feats), "squat", band)
        fatigue.append(
            {"t": times, "angle": angles, "speed": None if speed is None else round(speed, 12)}
        )

    return {
        "width": width,
        "height": height,
        "fatigue": fatigue,
        "gesture": {"frames": gesture_frames, "steps": gesture_steps},
        "uncertainty": uncertainty,
        "anomaly": {
            "reps": [[None if math.isnan(r) else r, d, a, learn] for r, d, a, learn in reps],
            "results": anomaly,
        },
    }


if __name__ == "__main__":
    CV_MODULES_OUT.write_text(
        json.dumps(cv_module_cases(load_thresholds(Path("config/thresholds.json"))), indent=None)
        + "\n",
        encoding="utf-8",
    )
    GUARD_OUT.write_text(
        json.dumps(
            guard_cases(load_thresholds(Path("config/thresholds.json"))), separators=(",", ":")
        )
        + "\n",
        encoding="utf-8",
    )
    OUT.write_text(json.dumps(build(), separators=(",", ":")) + "\n", encoding="utf-8")
    RECOGNITION_OUT.write_text(
        json.dumps(
            recognition_cases(load_thresholds(Path("config/thresholds.json"))),
            separators=(",", ":"),
        )
        + "\n",
        encoding="utf-8",
    )
    for key, value in build()["scenarios"].items():
        result = value["expected"]
        print(
            key,
            [(r["counted"], r["errors"], r["form"]) for r in result["reps"]],
            sorted(set(result["fall"])),
        )
