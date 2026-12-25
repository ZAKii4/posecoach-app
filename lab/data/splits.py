"""Registry of the people in each set, and the freeze of the test set.

The registry is `data/splits.json`: lists of pseudonyms for `train`, `validation`, `test`
and `external` (public datasets used for tuning only, never for the final test). Freezing
stores a fingerprint of every recording of the test people; any later change is reported.

Usage:
    uv run python lab/data/splits.py check  [RECORDINGS_DIR]
    uv run python lab/data/splits.py freeze [RECORDINGS_DIR]
"""

import hashlib
import json
import sys
from pathlib import Path
from typing import Any

from posecoach.recording import PSEUDONYM

SETS = ("train", "validation", "test", "external")
REGISTRY = Path("data/splits.json")
RECORDINGS = Path("data/recordings")


def split_of(subject: str, splits: dict[str, Any]) -> str | None:
    """The set of a person, or None if the person is not registered."""
    return next((name for name in SETS if subject in splits.get(name, [])), None)


def fingerprint(splits: dict[str, Any], folder: Path) -> str:
    """Hash of the name and content of every recording of the test people."""
    digest = hashlib.sha256()
    for csv_path in sorted(folder.glob("*.csv")):
        json_path = csv_path.with_suffix(".json")
        if not json_path.exists():
            continue
        subject = json.loads(json_path.read_text(encoding="utf-8")).get("subject")
        if split_of(str(subject), splits) == "test":
            digest.update(csv_path.name.encode())
            digest.update(csv_path.read_bytes())
            digest.update(json_path.read_bytes())
    return digest.hexdigest()


def check_splits(splits: dict[str, Any], folder: Path | None) -> list[str]:
    """Problems of the registry; with a folder, also checks the frozen test set."""
    errors = []
    seen: dict[str, str] = {}
    for name in SETS:
        for subject in splits.get(name, []):
            if not PSEUDONYM.fullmatch(str(subject)):
                errors.append(f"{subject!r} in {name}: a pseudonym like s01 is required")
            if subject in seen:
                errors.append(f"{subject} is in both {seen[subject]} and {name}")
            seen[subject] = name
    frozen = splits.get("frozen_sha256")
    if frozen and folder is not None and fingerprint(splits, folder) != frozen:
        errors.append("the frozen test set has changed (a file was modified, added or removed)")
    return errors


def freeze_test(registry: Path, folder: Path) -> str:
    """Store the fingerprint of the test recordings. Refuses to overwrite a freeze."""
    splits = json.loads(registry.read_text(encoding="utf-8"))
    if splits.get("frozen_sha256"):
        raise ValueError("the test set is already frozen")
    problems = check_splits(splits, None)
    if problems:
        raise ValueError("; ".join(problems))
    splits["frozen_sha256"] = fingerprint(splits, folder)
    registry.write_text(json.dumps(splits, indent=2) + "\n", encoding="utf-8")
    return splits["frozen_sha256"]


def main(argv: list[str]) -> int:
    if not argv or argv[0] not in ("check", "freeze"):
        print(__doc__, file=sys.stderr)
        return 2
    folder = Path(argv[1]) if len(argv) > 1 else RECORDINGS
    if argv[0] == "freeze":
        print(f"test set frozen: {freeze_test(REGISTRY, folder)}")
        return 0
    errors = check_splits(json.loads(REGISTRY.read_text(encoding="utf-8")), folder)
    print("\n".join(errors) if errors else "registry ok")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
