"""Import checks of the recordings (specification, section 7).

Usage: uv run python lab/data/validate.py REC.csv [REC.csv ...]
"""

import json
import sys
from pathlib import Path
from statistics import median

from data.annotations import ERROR_CODES
from data.splits import REGISTRY, split_of
from posecoach.core import load_thresholds
from posecoach.recording import REQUIRED_KEYS, read_recording

# Mirror of `recordableExercises` in app/lib/core/recording.dart ("adl": URFD daily activities).
EXERCISES = ("squat", "dips", "jump_squat", "rest", "fall", "sit", "lie_down", "bend", "adl")
# Mirror of `cameraLenses` in the same Dart file. The skeleton is never mirrored in the CSV.
CAMERA_LENSES = ("back", "front")


def validate_recording(path: Path, min_fps: float, splits: dict | None = None) -> list[str]:
    """Return the problems found; an empty list means the file is accepted."""
    try:
        frames, context = read_recording(path)
    except (OSError, ValueError, KeyError) as error:
        return [str(error)]

    errors = [f"missing context key: {key}" for key in REQUIRED_KEYS if key not in context]
    if len(frames) < 2:
        return errors + ["fewer than two images"]
    # Median step: images without a person leave gaps that are not a slow camera.
    fps = 1_000_000 / median(b.t - a.t for a, b in zip(frames, frames[1:], strict=False))
    if fps < min_fps:
        errors.append(f"{fps:.1f} images/s, at least {min_fps} expected")
    if any(not 0 <= p.v <= 1 for frame in frames for p in frame.landmarks):
        errors.append("visibility outside [0, 1]")
    if context.get("exercise") not in EXERCISES:
        errors.append(f"unknown exercise: {context.get('exercise')!r}")
    expected = context.get("expected_reps")
    if expected is not None and (not isinstance(expected, int) or expected < 0):
        errors.append(f"expected_reps must be a non-negative integer, got {expected!r}")
    performed = context.get("performed_reps")
    if performed is not None and (
        isinstance(performed, bool) or not isinstance(performed, int) or performed < 0
    ):
        errors.append(f"performed_reps must be a non-negative integer, got {performed!r}")
    fault = context.get("scripted_fault")
    if fault is not None and fault not in ERROR_CODES:
        errors.append(f"unknown scripted_fault: {fault!r}")
    lens = context.get("camera_lens")
    if lens is not None and lens not in CAMERA_LENSES:
        errors.append(f"unknown camera_lens: {lens!r}")
    if splits is not None and split_of(str(context.get("subject")), splits) is None:
        errors.append(f"subject {context.get('subject')} is not in data/splits.json")
    return errors


def main(argv: list[str]) -> int:
    thresholds = load_thresholds(Path("config/thresholds.json"))
    splits = json.loads(REGISTRY.read_text(encoding="utf-8")) if REGISTRY.exists() else None
    failed = 0
    for name in argv:
        errors = validate_recording(Path(name), thresholds["import"]["min_fps"], splits)
        failed += bool(errors)
        print(f"{name}: {'; '.join(errors) if errors else 'ok'}")
    return 1 if failed or not argv else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
