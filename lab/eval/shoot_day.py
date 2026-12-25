"""Filming day in one command: check, evaluate, draw, and write the tables of the report.

Steps on `data/recordings/`: import checks; live counts of the counting sheet written into the
JSON files (never once the test set is frozen); counting, posture, jumps, home falls and rates;
figures of the real recordings; classifier trained and exported when the training and validation
people cover the 4 classes; `make eval`. Everything goes to `docs/results/shoot_summary.md`,
French Markdown tables ready for the report.

The people of the test set are held back everywhere (tables, figures, classifier) until
`--final-after-freeze`. That flag never freezes anything: it refuses to run unless
`lab/data/splits.py freeze` was done before and the files have not changed since.

Sheets: `data/annotations/` (not in Git) when the file is there, else `docs/templates/`.

Run: make shoot-report      or, for the one final evaluation:
     PYTHONPATH=lab uv run python lab/eval/shoot_day.py --final-after-freeze
Options: --folder DIR  --out FILE  --no-figures  --no-train
"""

import argparse
import contextlib
import datetime
import io
import json
import sys
from pathlib import Path
from statistics import median
from typing import Any

import matplotlib.pyplot as plt

from data.apply_counts import apply_counts, read_sheet
from data.splits import RECORDINGS, REGISTRY, SETS, check_splits, split_of
from data.validate import validate_recording
from eval import (
    eval_counting,
    eval_jump,
    eval_posture,
    figure_biomech,
    figure_recording,
    figure_rep_details,
    run_all,
)
from eval.eval_fall import wilson
from posecoach.core import load_thresholds
from posecoach.fall import FallDetector, FallState
from posecoach.recording import read_recording
from train import export, train_classifier

ROOT = Path(__file__).resolve().parents[2]
SUMMARY = ROOT / "docs" / "results" / "shoot_summary.md"
TODO = "[À MESURER AU TOURNAGE — commande : make shoot-report]"
JUMP_TODO = TODO.replace("make shoot-report", "measure_slowmo_jumps.py puis make shoot-report")
FALL_KINDS = ("fall", "lie_down", "sit", "bend", "rest")
SET_NAMES = {
    "train": "entraînement",
    "validation": "validation",
    "test": "test",
    "external": "externe",
    None: "non inscrite",
}


def sheet_path(name: str) -> Path:
    """The filled copy kept out of Git when it exists, else the sheet of the team folder."""
    private = ROOT / "data" / "annotations" / name
    return private if private.exists() else ROOT / "docs" / "templates" / name


def contexts(folder: Path) -> dict[Path, dict[str, Any]]:
    """Context of each recording (a CSV with its JSON), by CSV path."""
    return {
        p: json.loads(p.with_suffix(".json").read_text(encoding="utf-8"))
        for p in sorted(folder.glob("rec_*.csv"))
        if p.with_suffix(".json").exists()
    }


def rates(paths: list[Path]) -> list[dict[str, Any]]:
    """Median analysed images per second, by device named in the context."""
    by_device: dict[str, list[float]] = {}
    for path in paths:
        frames, context = read_recording(path)
        steps = [b.t - a.t for a, b in zip(frames, frames[1:], strict=False)]
        if steps:
            device = str(context.get("device", "inconnu"))
            by_device.setdefault(device, []).append(1e6 / median(steps))
    return [
        {"device": d, "series": len(v), "fps": median(v), "slowest": min(v)}
        for d, v in sorted(by_device.items())
    ]


def home_falls(paths: list[Path], config: dict[str, Any]) -> list[dict[str, Any]]:
    """What the fall detector says of each recording of a fall or of a daily activity."""
    out = []
    for path in paths:
        frames, context = read_recording(path)
        if context["exercise"] not in FALL_KINDS:
            continue
        detector = FallDetector(config)
        states = {detector.process(frame) for frame in frames}
        out.append(
            {
                "file": path.stem,
                "kind": context["exercise"],
                "confirming": bool(states & {FallState.CONFIRMING, FallState.ALERT}),
                "alert": FallState.ALERT in states,
                "seconds": (frames[-1].t - frames[0].t) / 1e6 if frames else 0.0,
            }
        )
    return out


def draw(paths: list[Path], out_dir: Path) -> tuple[list[str], list[str]]:
    """Figures of the first correct profile series of each person and exercise."""
    out_dir.mkdir(parents=True, exist_ok=True)
    done: list[str] = []
    problems: list[str] = []
    seen = set()
    for path in paths:
        context = json.loads(path.with_suffix(".json").read_text(encoding="utf-8"))
        key = (context["subject"], context["exercise"])
        wanted = context["exercise"] in ("squat", "dips", "jump_squat")
        if not wanted or context.get("scripted_fault") or context["view"] != "profil":
            continue
        if key in seen or "expected_reps" not in context:  # a trial without a scenario
            continue
        seen.add(key)
        # Mobility and balance over the feet have no meaning for dips.
        modules = [figure_recording]
        if context["exercise"] == "squat":
            modules += [figure_biomech, figure_rep_details]
        for module in modules:
            try:
                with contextlib.redirect_stdout(io.StringIO()):
                    if module.main([str(path)], out_dir) == 0:
                        done.append(f"{path.stem} ({module.__name__.rsplit('.', 1)[-1]})")
            except (ValueError, ZeroDivisionError, IndexError, AttributeError) as error:
                problems.append(f"figure {module.__name__} {path.stem}: {error}")
            plt.close("all")
    return done, problems


def collect(
    folder: Path,
    config: dict[str, Any],
    splits: dict[str, Any],
    counting_sheet: Path,
    jump_sheet: Path,
    final: bool = False,
) -> dict[str, Any]:
    """Every measure of the day. Writes only `performed_reps`, and only before the freeze."""
    if final and not splits.get("frozen_sha256"):
        raise ValueError("--final-after-freeze: run `lab/data/splits.py freeze` first")
    problems = check_splits(splits, folder)
    if final and problems:
        raise ValueError("; ".join(problems))

    if splits.get("frozen_sha256"):
        counts_note = "jeu de test gelé : les fichiers ne sont plus modifiés"
    else:
        rows = read_sheet(counting_sheet) if counting_sheet.exists() else []
        filled = sum(bool(r.get("reps_faites")) for r in rows)
        problems += [f"feuille de comptage, {e}" for e in apply_counts(rows, folder)]
        counts_note = f"{filled} séries comptées à la main sur {len(rows)} lignes"

    known = contexts(folder)
    for path in known:
        found = validate_recording(path, config["import"]["min_fps"], splits)
        problems += [f"{path.stem}: {e}" for e in found]
    visible = [
        p for p, c in known.items() if final or split_of(str(c.get("subject")), splits) != "test"
    ]
    jumps = eval_jump.evaluate(
        read_sheet(jump_sheet) if jump_sheet.exists() else [], folder, config, splits, final
    )
    problems += [f"relevé des sauts, {e}" for e in jumps["errors"]]
    people: dict[str | None, set[str]] = {}
    for context in known.values():
        subject = str(context.get("subject"))
        people.setdefault(split_of(subject, splits), set()).add(subject)
    return {
        "final": final,
        "recordings": len(known),
        "people": {k: sorted(people[k]) for k in (*SETS, None) if k in people},
        "held_back": len(known) - len(visible),
        "counts_note": counts_note,
        "counting": eval_counting.evaluate_folder(folder, config, splits, final),
        "posture": eval_posture.evaluate_folder(folder, config, splits, final),
        "jumps": jumps,
        "falls": home_falls(visible, config),
        "rates": rates(visible),
        "visible": visible,
        "problems": problems,
    }


def number(value: float, digits: int = 1) -> str:
    return f"{value:.{digits}f}".replace(".", ",")


def percent(good: int, total: int) -> str:
    """`7/8 = 87,5 % [52,9 ; 97,8]`, Wilson 95 %; `n/a` without a case."""
    if not total:
        return "n/a"
    low, high = wilson(good, total)
    return (
        f"{good}/{total} = {number(100 * good / total)} % "
        f"[{number(100 * low)} ; {number(100 * high)}]"
    )


def table(header: list[str], rows: list[list[Any]]) -> list[str]:
    lines = ["| " + " | ".join(header) + " |", "|" + "---|" * len(header)]
    return lines + ["| " + " | ".join(str(c) for c in row) + " |" for row in rows] + [""]


def counting_section(report: dict[str, Any]) -> list[str]:
    scored = report["counting"]["scored"]
    if not scored:
        return [TODO, ""]
    lines = table(
        ["Personne", "Jeu", "Exercice", "Série", "Compté", "Réel", "Référence"],
        [
            [
                r["subject"],
                SET_NAMES.get(r["split"], "non inscrite"),
                r["exercise"],
                r["file"].removesuffix(".csv"),
                r["predicted"],
                r["expected"],
                "comptée à la main" if r["reference"] == "performed_reps" else "annoncée",
            ]
            for r in scored
        ],
    )
    groups = [("Tous", scored)]
    exercises = sorted({r["exercise"] for r in scored})
    if len(exercises) > 1:
        groups += [(e, [r for r in scored if r["exercise"] == e]) for e in exercises]
    rows = []
    for name, group in groups:
        s = eval_counting.summarize(group)
        interval = "une seule personne : pas d'intervalle"
        if "mae_ci" in s:
            interval = f"[{number(s['mae_ci'][0], 3)} ; {number(s['mae_ci'][1], 3)}]"
        within = sum(abs(r["predicted"] - r["expected"]) <= 1 for r in group)
        rows.append(
            [name, s["series"], s["people"], number(s["mae"], 3), interval]
            + [f"{within}/{s['series']} = {number(100 * s['obo'])} %"]
        )
    return lines + table(
        ["Exercice", "Séries", "Personnes", "MAE relative", "IC 95 % (par personne)", "OBO"], rows
    )


def posture_section(report: dict[str, Any]) -> list[str]:
    reps = report["posture"]["reps"]
    if not reps:
        return [TODO, ""]
    rows = []
    for exercise in sorted({e for e, _, _ in reps}):
        chosen = [(fault, codes) for e, fault, codes in reps if e == exercise]
        for code, s in eval_posture.score_codes(chosen).items():
            if s["tp"] + s["fp"] + s["fn"]:
                rows.append(
                    [exercise, f"`{code}`", s["tp"], s["fp"], s["fn"]]
                    + [percent(s["tp"], s["tp"] + s["fp"]), percent(s["tp"], s["tp"] + s["fn"])]
                )
    if not rows:
        return [f"{len(reps)} répétitions, aucune faute demandée ni signalée.", ""]
    head = ["Exercice", "Faute", "VP", "FP", "FN", "Précision", "Rappel"]
    return table(head, rows) + [
        f"{len(reps)} répétitions. Les intervalles de Wilson supposent des répétitions "
        "indépendantes ; celles d'une même personne ne le sont pas, ils sont donc trop étroits.",
        "",
    ]


def jump_section(report: dict[str, Any]) -> list[str]:
    pairs = report["jumps"]["pairs"]
    if not pairs:
        return [JUMP_TODO, ""]
    rows = [
        [
            p["subject"],
            p["jump"],
            number(100 * p["reference_m"]),
            number(100 * p["app_m"]),
            number(100 * (p["app_m"] - p["reference_m"])),
        ]
        for p in pairs
    ]
    s = eval_jump.summarize(pairs)
    return table(["Personne", "Saut", "Ralenti (cm)", "App (cm)", "Écart (cm)"], rows) + [
        f"{s['jumps']} sauts, {s['people']} personne(s) : erreur absolue moyenne "
        f"{number(s['mae_cm'])} cm, biais {number(s['bias_cm'])} cm, "
        f"maximum {number(s['max_abs_cm'])} cm.",
        "",
    ]


def fall_section(report: dict[str, Any]) -> list[str]:
    falls = report["falls"]
    if not falls:
        return [TODO, ""]
    rows = []
    for kind in FALL_KINDS:
        group = [f for f in falls if f["kind"] == kind]
        if group:
            minutes = sum(f["seconds"] for f in group) / 60
            confirming = sum(f["confirming"] for f in group)
            alerts = sum(f["alert"] for f in group)
            rows.append([kind, len(group), number(minutes), confirming, alerts])
    head = ["Scénario", "Enregistrements", "Minutes", "Impact puis couché", "Alerte (5 s)"]
    return table(head, rows) + [
        "Attendu : une alerte pour chaque chute où la personne reste au sol, aucune ailleurs. "
        "Une chute « se relever seul » ne doit pas aller jusqu'à l'alerte : la lire à part.",
        "",
    ]


def markdown(report: dict[str, Any], when: str, commit: str) -> str:
    final = report["final"]
    mode = (
        "ÉVALUATION FINALE, jeu de test gelé inclus"
        if final
        else "DÉVELOPPEMENT, personnes de test écartées"
    )
    people = " ; ".join(f"{SET_NAMES[k]} : {', '.join(v)}" for k, v in report["people"].items())
    lines = [
        "# Résultats du tournage",
        "",
        f"Produit par `make shoot-report` le {when} (commit {commit}). Mode : **{mode}**.",
        "",
        f"- Enregistrements : {report['recordings']}, dont {report['held_back']} écartés (test).",
        f"- Personnes : {people or 'aucune'}.",
        f"- Vérité terrain du comptage : {report['counts_note']}.",
        "",
        "## Comptage",
        "",
        *counting_section(report),
    ]
    shallow = report["counting"]["shallow_by_design"]
    if shallow:
        lines += [
            f"{len(shallow)} séries volontairement pas assez basses : jugées en posture, "
            "pas en comptage.",
            "",
        ]
    lines += ["## Posture, par faute demandée", "", *posture_section(report)]
    lines += ["## Hauteur de saut contre ralenti", "", *jump_section(report)]
    lines += ["## Chutes et activités filmées à la maison", "", *fall_section(report)]
    lines += ["## Cadence d'analyse par appareil", ""]
    if report["rates"]:
        lines += table(
            ["Appareil", "Séries", "Images/s (médiane)", "Série la plus lente"],
            [
                [r["device"], r["series"], number(r["fps"]), number(r["slowest"])]
                for r in report["rates"]
            ],
        )
    else:
        lines += [TODO, ""]
    lines += ["## Classifieur d'exercice", "", report.get("classifier", TODO), ""]
    lines += ["## Figures", ""]
    lines += [f"- {name}" for name in report.get("figures", [])] or ["Aucune."]
    lines += ["", "## À corriger", ""]
    lines += [f"- {p}" for p in report["problems"]] or ["Rien."]
    return "\n".join(lines) + "\n"


def classifier(folder: Path, config: dict, splits: dict, final: bool) -> str:
    """Train and export when the filmed people cover the 4 classes; the sentence of the report."""
    data = train_classifier.real_dataset(config, folder, splits, final)
    if not train_classifier.has_every_label(data):
        return (
            "[À MESURER AU TOURNAGE — commande : make train && make export] Les personnes "
            "d'entraînement et de validation ne couvrent pas encore les 4 classes : le "
            "prototype synthétique reste en place."
        )
    if train_classifier.main(["--include-test"] if final else []) or export.main():
        raise ValueError("training or export failed")
    result = json.loads((ROOT / "docs" / "results" / "classifier.json").read_text())
    on = "test" if final and data["test"] else "validation"
    return (
        f"Entraîné sur les personnes filmées et exporté. Sur les personnes de {on} : exactitude "
        f"{number(100 * result['test_accuracy'])} %, F1 macro {number(result['test_macro_f1'], 3)},"
        f" ECE {number(result['test_ece_calibrated'], 3)}. Régénérer ensuite les fixtures Dart "
        "(`make_parity_fixtures.py`) et relancer les tests."
    )


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--folder", type=Path, default=ROOT / RECORDINGS)
    parser.add_argument("--registry", type=Path, default=ROOT / REGISTRY)
    parser.add_argument("--counts", type=Path, default=sheet_path("feuille-comptage.csv"))
    parser.add_argument("--jumps", type=Path, default=sheet_path("releve-sauts.csv"))
    parser.add_argument("--out", type=Path, default=SUMMARY)
    parser.add_argument("--no-figures", action="store_true")
    parser.add_argument("--no-train", action="store_true")
    parser.add_argument("--final-after-freeze", action="store_true")
    args = parser.parse_args(argv)
    # Another folder is a trial: it must not touch the models, figures and results of the project.
    trial = args.folder.resolve() != (ROOT / RECORDINGS).resolve()
    if trial and args.out == SUMMARY:
        print("--folder needs --out: a trial never replaces the real summary", file=sys.stderr)
        return 2
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    splits = json.loads(args.registry.read_text(encoding="utf-8"))
    final = args.final_after_freeze
    try:
        report = collect(args.folder, config, splits, args.counts, args.jumps, final)
        if not args.no_figures:
            figures = args.out.parent if trial else ROOT / "docs" / "figures"
            report["figures"], problems = draw(report["visible"], figures)
            report["problems"] += problems
        if not args.no_train and not trial:
            report["classifier"] = classifier(args.folder, config, splits, final)
    except ValueError as error:
        print(error, file=sys.stderr)
        return 2
    if not trial:
        run_all.main()
    text = markdown(report, datetime.date.today().isoformat(), run_all.commit())
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(text, encoding="utf-8")
    print(text)
    print(f"{args.out} written")
    return 1 if report["problems"] else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
