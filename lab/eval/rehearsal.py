"""Dress rehearsal of the filming day: the whole evaluation chain on simulated people.

It writes, in a folder of its own (never `data/`), what the team will have after filming:
recordings of six made-up people (pseudonyms s91 to s96, reserved for this simulation), the
counting sheet and the jump sheet filled in by a teammate, and a registry of the sets. Then it runs
the real steps in order: validate, freeze the test set, write the live counts, evaluate counting,
posture and jumps (test people held back), and the final run with the test set.

The skeletons are synthetic: THE NUMBERS PRINTED ARE NOT RESULTS. The rehearsal only proves that
each step accepts the files of the protocol and that the frozen test set stays out.

Run: PYTHONPATH=lab uv run python lab/eval/rehearsal.py FOLDER
"""

import csv
import json
import math
import random
import sys
from pathlib import Path
from typing import Any

from data.apply_counts import apply_counts, read_sheet
from data.splits import check_splits, freeze_test
from data.validate import validate_recording
from eval.eval_counting import evaluate_folder
from eval.eval_counting import summarize as summarize_counting
from eval.eval_jump import evaluate as evaluate_jumps
from eval.eval_jump import summarize as summarize_jumps
from eval.eval_posture import detect, score_codes
from posecoach.core import Landmark, PoseFrame, load_thresholds
from posecoach.recording import write_recording

ROOT = Path(__file__).resolve().parents[2]
DATE = "2027-01-09"  # a made-up filming day
FPS, SLOW_FPS = 25, 240
WIDTH, HEIGHT = 480, 640
PEOPLE = ("s91", "s92", "s93", "s94", "s95", "s96")
SPLITS = {"train": list(PEOPLE[:4]), "validation": [PEOPLE[4]], "test": [PEOPLE[5]]}
# (exercise, scripted fault, announced repetitions): a short version of the protocol.
SERIES = (
    ("squat", None, 8),
    ("squat", "depth", 5),
    ("squat", "trunk", 5),
    ("jump_squat", None, 3),
)


def figure(knee: float, lean: float, lift: float = 0.0) -> dict[int, tuple[float, float]]:
    """Profile stick figure in pixels: legs of 100 px, torso of 120 px, feet at y = 560."""
    points = {}
    for side, offset in enumerate((-4.0, 4.0)):
        ankle = (240 + offset, 560.0 - lift)
        knee_point = (ankle[0], ankle[1] - 100)  # shin vertical
        thigh = math.radians(180 - knee)  # from the upward vertical, hips going back
        hip = (knee_point[0] - 100 * math.sin(thigh), knee_point[1] - 100 * math.cos(thigh))
        slope = math.radians(lean)
        shoulder = (hip[0] + 120 * math.sin(slope), hip[1] - 120 * math.cos(slope))
        wrist = (shoulder[0] + 50, shoulder[1] + 10)
        elbow = (shoulder[0] + 25, shoulder[1] + 40)
        for index, point in zip(
            (11, 13, 15, 23, 25, 27), (shoulder, elbow, wrist, hip, knee_point, ankle), strict=True
        ):
            points[index + side] = point
    points[0] = (points[11][0] + 15, points[11][1] - 45)  # nose
    return points


def squat_cycle(rng: random.Random, low: float, lean_max: float) -> list[dict]:
    """One repetition: down and up, about 2 s, the trunk leaning more at the bottom."""
    n = rng.randint(44, 56)
    out = []
    for i in range(n):
        phase = (1 - math.cos(2 * math.pi * i / n)) / 2
        knee = 175 - (175 - low) * phase
        out.append(figure(knee, lean_max * phase))
    return out


def jump_cycle(rng: random.Random, flight_s: float) -> list[dict]:
    """Crouch, a parabolic flight of `flight_s` seconds (ankle lift up to 60 px), landing."""
    crouch = [figure(175 - 85 * (1 - math.cos(math.pi * i / 15)) / 2, 25) for i in range(15)]
    rise = [figure(90 + 85 * i / 6, 25 * (1 - i / 6)) for i in range(1, 7)]
    steps = round(flight_s * FPS)
    air = [figure(178, 0, lift=240 * (i / steps) * (1 - i / steps)) for i in range(1, steps)]
    land = [figure(175 - 20 * math.sin(math.pi * i / 10), 5) for i in range(10)]
    stand = [figure(175, 0)] * rng.randint(20, 30)
    return crouch + rise + air + land + stand


def to_frames(script: list[dict], rng: random.Random) -> list[PoseFrame]:
    """Pixels to a recording: 1.5 px of noise, an occasional badly seen joint."""
    frames = []
    for i, points in enumerate(script):
        hidden = rng.choice([None] * 15 + [25, 27])
        landmarks = []
        for index in range(33):
            if index not in points:
                landmarks.append(Landmark(0.0, 0.0, 0.0, 0.0))
                continue
            x, y = (c + rng.gauss(0, 1.5) for c in points[index])
            v = 0.2 if index == hidden else 0.95
            landmarks.append(Landmark(round(x / WIDTH, 6), round(y / HEIGHT, 6), 0.0, v))
        frames.append(PoseFrame(i * 1_000_000 // FPS, tuple(landmarks), WIDTH, HEIGHT))
    return frames


def simulate(folder: Path, seed: int = 0) -> dict[str, Any]:
    """Write the recordings, the two sheets and the registry; return what was simulated."""
    rng = random.Random(seed)
    folder.mkdir(parents=True, exist_ok=True)
    counting, jumps = [], []
    for person in PEOPLE:
        depth = rng.uniform(80, 92)
        for k, (exercise, fault, announced) in enumerate(SERIES):
            # Now and then a person does one repetition less than announced.
            performed = announced - (rng.random() < 0.25)
            stand = [figure(175, 0)] * 25
            script = list(stand)
            flights = []
            for _ in range(performed):
                if exercise == "jump_squat":
                    flights.append(rng.uniform(0.32, 0.48))
                    script += jump_cycle(rng, flights[-1])
                elif fault == "depth":
                    script += squat_cycle(rng, rng.uniform(118, 128), 25) + [figure(175, 0)] * 5
                elif fault == "trunk":
                    script += squat_cycle(rng, depth, rng.uniform(55, 65)) + [figure(175, 0)] * 5
                else:
                    script += squat_cycle(rng, depth, 30) + [figure(175, 0)] * 5
            name = f"rec_{DATE.replace('-', '')}_{person}_{exercise}_profil_mlkit_{k}"
            context = {
                "subject": person,
                "exercise": exercise,
                "view": "profil",
                "source": "mlkit",
                "device": "iPhone",
                "fps": FPS,
                "consent": True,
                "width": WIDTH,
                "height": HEIGHT,
                "expected_reps": announced,
            }
            if fault is not None:
                context["scripted_fault"] = fault
            write_recording(folder / f"{name}.csv", to_frames(script + stand, rng), context)
            row = {"exercice": exercise, "sujet": person, "faute": fault or "aucune"}
            counting.append({**row, "reps_annoncees": announced, "reps_faites": performed})
            for number, flight in enumerate(flights, start=1):
                jumps.append({**row, "saut": number, "images_vol": round(flight * SLOW_FPS)})
    sheet = folder / "feuille-comptage.csv"
    with sheet.open("w", newline="", encoding="utf-8") as file:
        writer = csv.writer(file, delimiter=";")
        writer.writerow(
            [
                "date",
                "sujet",
                "exercice",
                "vue",
                "faute",
                "reps_annoncees",
                "reps_faites",
                "fichier",
                "remarque",
            ]
        )
        for r in counting:
            writer.writerow(
                [
                    DATE,
                    r["sujet"],
                    r["exercice"],
                    "profil",
                    r["faute"],
                    r["reps_annoncees"],
                    r["reps_faites"],
                    "",
                    "",
                ]
            )
    jump_sheet = folder / "releve-sauts.csv"
    with jump_sheet.open("w", newline="", encoding="utf-8") as file:
        writer = csv.writer(file, delimiter=";")
        writer.writerow(
            [
                "date",
                "sujet",
                "exercice",
                "vue",
                "faute",
                "saut",
                "images_vol",
                "fps_ralenti",
                "fichier",
                "remarque",
            ]
        )
        for r in jumps:
            writer.writerow(
                [
                    DATE,
                    r["sujet"],
                    r["exercice"],
                    "profil",
                    r["faute"],
                    r["saut"],
                    r["images_vol"],
                    SLOW_FPS,
                    "",
                    "",
                ]
            )
    registry = folder / "splits.json"
    registry.write_text(json.dumps({**SPLITS, "external": []}, indent=2) + "\n")
    return {"sheet": sheet, "jump_sheet": jump_sheet, "registry": registry}


def rehearse(folder: Path, seed: int = 0) -> dict[str, Any]:
    """Every step of the evaluation day; `problems` lists what went wrong (empty: all good)."""
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    paths = simulate(folder, seed)
    splits = json.loads(paths["registry"].read_text())
    problems: list[str] = []
    report: dict[str, Any] = {}

    recordings = sorted(folder.glob("rec_*.csv"))
    for path in recordings:
        problems += [f"{path.name}: {e}" for e in validate_recording(path, 15, splits)]
    report["recordings"] = len(recordings)

    # The live counts are written into the JSON files: freeze only afterwards (found by the
    # first rehearsal: freezing first made the test set look modified).
    problems += apply_counts(read_sheet(paths["sheet"]), folder)
    written = [json.loads(p.read_text()).get("performed_reps") for p in folder.glob("rec_*.json")]
    report["performed_written"] = sum(v is not None for v in written)

    report["frozen"] = freeze_test(paths["registry"], folder)
    splits = json.loads(paths["registry"].read_text())
    problems += check_splits(splits, folder)

    counting = evaluate_folder(folder, config, splits)
    report["counting_held_back"] = len(counting["held_back_test"])
    report["counting_shallow"] = len(counting["shallow_by_design"])
    report["counting"] = summarize_counting(counting["scored"])
    report["counting_reference"] = sorted({r["reference"] for r in counting["scored"]})

    reps: list[tuple[str | None, set[str]]] = []
    held = 0
    for path in recordings:
        found, context = detect(path, config)
        if context["subject"] in splits["test"]:
            held += 1
            continue
        if context["exercise"] == "squat":
            reps += [(context.get("scripted_fault"), codes) for codes in found]
    report["posture_held_back"] = held
    report["posture"] = {
        code: s for code, s in score_codes(reps).items() if s["tp"] + s["fp"] + s["fn"]
    }

    jumps = evaluate_jumps(read_sheet(paths["jump_sheet"]), folder, config, splits)
    problems += jumps["errors"]
    report["jumps_held_back"] = len(jumps["held_back_test"])
    report["jumps"] = summarize_jumps(jumps["pairs"])

    final = evaluate_folder(folder, config, splits, include_test=True)
    report["final_people"] = summarize_counting(final["scored"])["people"]
    problems += check_splits(splits, folder)  # nothing was changed by the evaluation
    report["problems"] = problems
    return report


def main(argv: list[str]) -> int:
    if len(argv) != 1:
        print(__doc__, file=sys.stderr)
        return 2
    folder = Path(argv[0])
    if folder.resolve().is_relative_to((ROOT / "data").resolve()):
        print("refused: the rehearsal never writes into data/", file=sys.stderr)
        return 2
    if folder.exists() and any(folder.iterdir()):
        print(f"refused: {folder} is not empty", file=sys.stderr)
        return 2
    r = rehearse(folder)
    print("SIMULATED PEOPLE: these numbers are not results.\n")
    print(f"1. validate: {r['recordings']} recordings")
    print(f"2. live counts written: {r['performed_written']} series")
    print(f"3. freeze the test set: {r['frozen'][:12]}...")
    c = r["counting"]
    print(
        f"4. counting: {c['series']} series, {c['people']} people, reference "
        f"{r['counting_reference']}, MAE {c['mae']:.3f}, OBO {c['obo']:.0%}, "
        f"{r['counting_held_back']} test series held back, "
        f"{r['counting_shallow']} scripted shallow series left to posture"
    )
    print(f"5. posture ({r['posture_held_back']} test series held back):")
    for code, s in r["posture"].items():
        print(f"   {code:6s} TP {s['tp']:3d} FP {s['fp']:3d} FN {s['fn']:3d}")
    j = r["jumps"]
    if j["jumps"]:
        print(
            f"6. jumps: {j['jumps']} jumps, {j['people']} people, MAE {j['mae_cm']:.1f} cm, "
            f"bias {j['bias_cm']:+.1f} cm, {r['jumps_held_back']} test series held back"
        )
    else:
        print("6. jumps: none paired")
    print(f"7. final run with the test set: {r['final_people']} people")
    print("\nproblems:" if r["problems"] else "\nno problem: every step ran.")
    for p in r["problems"]:
        print(f"   {p}")
    return 1 if r["problems"] else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
