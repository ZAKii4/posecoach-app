"""Synthetic people doing squats, jump squats, dips and resting, for the exercise classifier.

A 3D stick figure (y up, z forward, x to the person's left) with per-person segment lengths,
tempo, depth and camera placement, projected in profile or from the front and turned into
33-point `PoseFrame`s with pixel noise and occasional hidden joints. Each frame carries its
label: the standing parts between and around repetitions are "rest".

THIS IS A PROTOTYPE DATASET: the classifier trained on it must be retrained on the filmed
people (decision A6). Nothing here is a measurement.
"""

import math
import random
from dataclasses import dataclass

from posecoach.core import Landmark, PoseFrame

LABELS = ("squat", "dips", "jump_squat", "rest")
FPS = 30
WIDTH, HEIGHT = 720, 1280

Vec = tuple[float, float, float]


@dataclass(frozen=True)
class Person:
    shin: float
    thigh: float
    torso: float
    upper_arm: float
    forearm: float
    hips: float
    shoulders: float
    tempo: float  # 1 = a 2 s repetition
    depth: float  # lowest knee angle of a squat
    dip_depth: float  # lowest elbow angle of a dip
    noise_px: float


def person(rng: random.Random) -> Person:
    k = rng.uniform(0.9, 1.1)
    return Person(
        shin=0.43 * k * rng.uniform(0.95, 1.05),
        thigh=0.45 * k * rng.uniform(0.95, 1.05),
        torso=0.52 * k * rng.uniform(0.95, 1.05),
        upper_arm=0.30 * k,
        forearm=0.27 * k,
        hips=0.17 * k,
        shoulders=0.36 * k,
        tempo=rng.uniform(0.7, 1.4),
        depth=rng.uniform(70, 105),
        dip_depth=rng.uniform(80, 105),
        noise_px=rng.uniform(1.0, 3.0),
    )


def _add(a: Vec, b: Vec) -> Vec:
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def _dir(angle_deg: float, length: float) -> Vec:
    """Sagittal vector at `angle_deg` from the upward vertical, positive forward."""
    r = math.radians(angle_deg)
    return (0.0, length * math.cos(r), length * math.sin(r))


def standing_body(
    p: Person, knee: float, lean: float, shin_tilt: float, lift: float, arms: str, sway: float
) -> dict[int, Vec]:
    """Feet on the floor (raised by `lift` m), knees at `knee` degrees, trunk leaning `lean`."""
    points: dict[int, Vec] = {}
    thigh_angle = shin_tilt - (180 - knee)
    for side, sign in ((0, 1), (1, -1)):
        x = sign * p.hips / 2 + sway
        ankle = (x, lift, 0.0)
        knee_point = _add(ankle, _dir(shin_tilt, p.shin))
        hip = _add(knee_point, _dir(thigh_angle, p.thigh))
        points[27 + side], points[25 + side], points[23 + side] = ankle, knee_point, hip
        points[29 + side] = _add(ankle, (0.0, -0.03, -0.06))
        points[31 + side] = _add(ankle, (0.0, -0.04, 0.17))
    mid_hip = tuple((points[23][i] + points[24][i]) / 2 for i in range(3))
    neck = _add(mid_hip, _dir(lean, p.torso))
    for side, sign in ((0, 1), (1, -1)):
        shoulder = (neck[0] + sign * p.shoulders / 2, neck[1], neck[2])
        if arms == "forward":
            elbow = _add(shoulder, (0.0, 0.0, p.upper_arm))
            wrist = _add(elbow, (0.0, 0.0, p.forearm))
        elif arms == "hips":
            elbow = _add(shoulder, (sign * 0.12, -p.upper_arm * 0.8, -0.1))
            wrist = (mid_hip[0] + sign * p.hips * 0.7, mid_hip[1] + 0.05, mid_hip[2])
        elif arms == "crossed":
            elbow = _add(shoulder, (0.0, -p.upper_arm * 0.9, 0.1))
            wrist = (neck[0] - sign * p.shoulders * 0.3, neck[1] - 0.12, neck[2] + 0.12)
        else:  # down
            elbow = _add(shoulder, (sign * 0.03, -p.upper_arm, 0.0))
            wrist = _add(elbow, (0.0, -p.forearm, 0.02))
        points[11 + side], points[13 + side], points[15 + side] = shoulder, elbow, wrist
        points[19 + side] = _add(wrist, (0.0, -0.06, 0.03))
    head = _add(neck, _dir(lean, 0.22))
    points[0] = _add(head, (0.0, 0.0, 0.08))
    points[7], points[8] = _add(head, (0.07, 0.0, 0.0)), _add(head, (-0.07, 0.0, 0.0))
    return points


def dip_body(p: Person, elbow: float, lean: float, knee: float) -> dict[int, Vec]:
    """Hands fixed on parallel bars at 1.1 m, body hanging, elbows at `elbow` degrees."""
    points: dict[int, Vec] = {}
    for side, sign in ((0, 1), (1, -1)):
        x = sign * (p.shoulders / 2 + 0.03)
        wrist = (x, 1.1, 0.0)
        elbow_point = _add(wrist, (0.0, p.forearm, -0.05))
        upper = 180 - elbow  # angle of the upper arm from the upward vertical, going forward
        shoulder = _add(elbow_point, _dir(upper, p.upper_arm))
        points[15 + side], points[13 + side], points[11 + side] = wrist, elbow_point, shoulder
        points[19 + side] = _add(wrist, (0.0, -0.03, 0.08))
    neck = tuple((points[11][i] + points[12][i]) / 2 for i in range(3))
    mid_hip = _add(neck, _dir(180 + lean, p.torso))
    for side, sign in ((0, 1), (1, -1)):
        hip = (mid_hip[0] + sign * p.hips / 2, mid_hip[1], mid_hip[2])
        knee_point = _add(hip, _dir(180 + 10, p.thigh))
        ankle = _add(knee_point, _dir(180 + 10 - (180 - knee), p.shin))
        points[23 + side], points[25 + side], points[27 + side] = hip, knee_point, ankle
        points[29 + side] = _add(ankle, (0.0, 0.03, -0.05))
        points[31 + side] = _add(ankle, (0.0, -0.05, 0.12))
    head = _add(neck, _dir(-lean, 0.22))
    points[0] = _add(head, (0.0, 0.0, 0.08))
    points[7], points[8] = _add(head, (0.07, 0.0, 0.0)), _add(head, (-0.07, 0.0, 0.0))
    return points


def _bell(i: int, n: int) -> float:
    return (1 - math.cos(2 * math.pi * i / n)) / 2


def series(rng: random.Random, p: Person, label: str, reps: int) -> list[tuple[dict, str]]:
    """(3D points, label) per frame: rest, `reps` repetitions with short rests, rest."""
    arms = rng.choice(["forward", "forward", "crossed", "hips"])

    def rest(seconds: float) -> list[tuple[dict, str]]:
        n = round(seconds * FPS)
        style = rng.choice(["down", "down", "hips", "crossed", "forward"])
        phase = rng.uniform(0, 6.3)
        out = []
        for i in range(n):
            sway = 0.015 * math.sin(phase + i / FPS * 1.3)
            knee = 175 + 3 * math.sin(phase + i / FPS * 0.7)
            out.append((standing_body(p, knee, 3, 2, 0.0, style, sway), "rest"))
        return out

    frames = rest(rng.uniform(1.5, 3.5))
    for _ in range(reps):
        n = round(2.0 * p.tempo * FPS * rng.uniform(0.9, 1.1))
        if label == "squat":
            low = p.depth + rng.uniform(-5, 5)
            for i in range(n):
                b = _bell(i, n)
                frames.append(
                    (standing_body(p, 175 - (175 - low) * b, 35 * b, 25 * b, 0.0, arms, 0.0), label)
                )
        elif label == "jump_squat":
            for i in range(n // 2):
                b = _bell(i, n)  # first half: down and half-way back up
                frames.append(
                    (standing_body(p, 175 - 80 * b, 30 * b, 22 * b, 0.0, arms, 0.0), label)
                )
            flight = rng.uniform(0.3, 0.5)
            steps = round(flight * FPS)
            for i in range(steps):
                height = 9.81 / 2 * (i / FPS) * (flight - i / FPS)
                frames.append((standing_body(p, 178, 0, 0, height, arms, 0.0), label))
            for i in range(round(0.4 * FPS)):
                b = math.sin(math.pi * i / (0.4 * FPS))
                frames.append(
                    (standing_body(p, 175 - 30 * b, 10 * b, 10 * b, 0.0, arms, 0.0), label)
                )
        else:  # dips
            low = p.dip_depth + rng.uniform(-5, 5)
            knee = rng.uniform(100, 170)
            for i in range(n):
                b = _bell(i, n)
                frames.append((dip_body(p, 172 - (172 - low) * b, 8 + 15 * b, knee), label))
        if rng.random() < 0.3:
            frames += rest(rng.uniform(0.3, 1.0)) if label != "dips" else []
    return frames + (rest(rng.uniform(1.5, 3.5)) if label != "dips" else [])


def rest_series(rng: random.Random, p: Person, seconds: float) -> list[tuple[dict, str]]:
    """Standing, shifting, moving the arms, walking a few steps: all "rest"."""
    out = []
    phase = rng.uniform(0, 6.3)
    style = rng.choice(["down", "hips", "crossed"])
    for i in range(round(seconds * FPS)):
        t = i / FPS
        sway = 0.05 * math.sin(phase + t * 0.9)
        knee = 172 + 6 * math.sin(phase + t * 2.1)
        if i % (4 * FPS) == 0:
            style = rng.choice(["down", "hips", "crossed", "forward"])
        out.append((standing_body(p, knee, 4 + 3 * math.sin(t), 3, 0.0, style, sway), "rest"))
    return out


@dataclass(frozen=True)
class Camera:
    view: str  # "profil" or "face"
    facing: int  # +1: the person faces image right in profile
    scale: float  # pixels per metre
    cx: float
    floor: float  # image y of the floor


def camera(rng: random.Random, view: str) -> Camera:
    scale = rng.uniform(380, 560)
    return Camera(
        view,
        rng.choice((1, -1)),
        scale,
        WIDTH / 2 + rng.uniform(-60, 60),
        HEIGHT - rng.uniform(120, 260),
    )


def project(points: dict[int, Vec], cam: Camera, rng: random.Random, noise: float) -> PoseFrame:
    landmarks = []
    hidden = rng.choice([None] * 20 + [13, 15, 25, 27])
    for index in range(33):
        if index not in points:
            landmarks.append(Landmark(0.0, 0.0, 0.0, 0.0))
            continue
        x, y, z = points[index]
        u = cam.cx + (cam.facing * z if cam.view == "profil" else -x) * cam.scale
        v = cam.floor - y * cam.scale
        u += rng.gauss(0, noise)
        v += rng.gauss(0, noise)
        far = cam.view == "profil" and (index % 2 == 0) == (cam.facing > 0) and index >= 11
        vis = 0.2 if index == hidden else (rng.uniform(0.6, 0.9) if far else 0.97)
        landmarks.append(Landmark(round(u / WIDTH, 6), round(v / HEIGHT, 6), 0.0, vis))
    return PoseFrame(0, tuple(landmarks), WIDTH, HEIGHT)


def recording(
    rng: random.Random, p: Person, label: str, view: str
) -> tuple[list[PoseFrame], list[str]]:
    """One synthetic recording (frames at 30 fps) and the label of each frame."""
    script = (
        rest_series(rng, p, rng.uniform(8, 15))
        if label == "rest"
        else series(rng, p, label, rng.randint(4, 8))
    )
    cam = camera(rng, view)
    frames, labels = [], []
    for k, (points, lab) in enumerate(script):
        f = project(points, cam, rng, p.noise_px)
        frames.append(PoseFrame(k * 1_000_000 // FPS, f.landmarks, f.width, f.height))
        labels.append(lab)
    return frames, labels
