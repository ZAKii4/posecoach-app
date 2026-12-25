"""Bring the files exported by the Lab screen into `data/recordings/`, checked.

Copies `rec_*.csv` with its `.json` from a folder (AirDrop puts them in ~/Downloads). A pair is
refused, with the reason, if the JSON is missing, validation fails (rate, keys, person not in
`data/splits.json`) or the target already exists. The source is never modified or deleted.

Run: PYTHONPATH=lab uv run python lab/data/ingest.py [SOURCE_FOLDER]
"""

import json
import shutil
import sys
from pathlib import Path
from typing import Any

from data.splits import RECORDINGS, REGISTRY
from data.validate import validate_recording
from posecoach.core import load_thresholds

ROOT = Path(__file__).resolve().parents[2]


def ingest(source: Path, target: Path, splits: dict[str, Any], min_fps: float) -> dict[str, Any]:
    accepted: list[str] = []
    refused: dict[str, list[str]] = {}
    for csv_path in sorted(source.glob("rec_*.csv")):
        json_path = csv_path.with_suffix(".json")
        if not json_path.exists():
            refused[csv_path.name] = ["the .json file is missing"]
            continue
        if (target / csv_path.name).exists() or (target / json_path.name).exists():
            refused[csv_path.name] = ["already in the target folder: not overwritten"]
            continue
        problems = validate_recording(csv_path, min_fps, splits)
        if problems:
            refused[csv_path.name] = problems
            continue
        target.mkdir(parents=True, exist_ok=True)
        shutil.copy2(csv_path, target / csv_path.name)
        shutil.copy2(json_path, target / json_path.name)
        accepted.append(csv_path.name)
    return {"accepted": accepted, "refused": refused}


def main(argv: list[str]) -> int:
    source = Path(argv[0]) if argv else Path.home() / "Downloads"
    config = load_thresholds(ROOT / "config" / "thresholds.json")
    splits = json.loads((ROOT / REGISTRY).read_text(encoding="utf-8"))
    report = ingest(source, ROOT / RECORDINGS, splits, config["import"]["min_fps"])
    for name in report["accepted"]:
        print(f"ok       {name}")
    for name, reasons in report["refused"].items():
        print(f"refused  {name}: {'; '.join(reasons)}")
    if not report["accepted"] and not report["refused"]:
        print(f"no rec_*.csv in {source}")
    return 1 if report["refused"] else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
