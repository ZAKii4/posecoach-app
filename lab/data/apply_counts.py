"""Write the repetitions counted live by a second person (`performed_reps`) into the JSON files.

The counting sheet (`docs/templates/feuille-comptage.csv`, `;` or `,` separated) has one row per
series: date (YYYY-MM-DD), sujet, exercice, vue, faute ("aucune" when none), reps_annoncees,
reps_faites, fichier (optional), remarque. A row is matched to the recording with the same date,
subject, exercise, view and scripted fault; a retake (two matches) needs the `fichier` column.
Only `performed_reps` is written; nothing is deleted. Errors are listed and leave files unchanged.

Run: PYTHONPATH=lab uv run python lab/data/apply_counts.py SHEET [FOLDER] [--dry-run] [--force]
"""

import csv
import json
import sys
from pathlib import Path

from data.splits import RECORDINGS


def read_sheet(path: Path) -> list[dict[str, str]]:
    """Rows of the sheet, keys and values stripped; `;` or `,` separated."""
    text = path.read_text(encoding="utf-8-sig")
    first = text.splitlines()[0] if text else ""
    delimiter = ";" if first.count(";") >= first.count(",") else ","
    rows = csv.DictReader(text.splitlines(), delimiter=delimiter)
    return [{(k or "").strip(): (v or "").strip() for k, v in row.items()} for row in rows]


def matches(path: Path, context: dict, row: dict[str, str]) -> bool:
    """Same date (from the file name), subject, exercise, view and scripted fault."""
    fault = row.get("faute", "")
    wanted_fault = None if fault in ("", "aucune") else fault
    return (
        path.name.startswith(f"rec_{row.get('date', '').replace('-', '')}_")
        and context.get("subject") == row.get("sujet")
        and context.get("exercise") == row.get("exercice")
        and context.get("view") == row.get("vue")
        and context.get("scripted_fault") == wanted_fault
    )


def apply_counts(
    rows: list[dict[str, str]], folder: Path, dry_run: bool = False, force: bool = False
) -> list[str]:
    """Write performed_reps for every valid row; return one message per row that failed."""
    errors: list[str] = []
    contexts = {p: json.loads(p.read_text()) for p in sorted(folder.glob("rec_*.json"))}
    for number, row in enumerate(rows, start=2):  # line 1 is the header
        where = f"line {number}"
        raw = row.get("reps_faites", "")
        if raw == "":
            continue  # not counted: nothing to write
        if not raw.isdigit():
            errors.append(f"{where}: reps_faites must be a whole number, got {raw!r}")
            continue
        if row.get("fichier"):
            candidates = [p for p in contexts if p.stem == row["fichier"].removesuffix(".json")]
        else:
            candidates = [p for p, c in contexts.items() if matches(p, c, row)]
        if len(candidates) != 1:
            hint = " (fill the fichier column)" if len(candidates) > 1 else ""
            errors.append(f"{where}: {len(candidates)} recordings match{hint}")
            continue
        path = candidates[0]
        context, count = contexts[path], int(raw)
        previous = context.get("performed_reps")
        if previous is not None and previous != count and not force:
            errors.append(f"{where}: {path.name} already has performed_reps={previous}")
            continue
        context["performed_reps"] = count
        if not dry_run:
            path.write_text(json.dumps(context, indent=2, ensure_ascii=False) + "\n")
    return errors


def main(argv: list[str]) -> int:
    paths = [a for a in argv if not a.startswith("--")]
    if not paths:
        print(__doc__)
        return 2
    folder = Path(paths[1]) if len(paths) > 1 else RECORDINGS
    rows = read_sheet(Path(paths[0]))
    errors = apply_counts(rows, folder, dry_run="--dry-run" in argv, force="--force" in argv)
    for error in errors:
        print(error)
    print(f"{len(rows)} rows, {len(errors)} errors" + (" (dry run)" if "--dry-run" in argv else ""))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
