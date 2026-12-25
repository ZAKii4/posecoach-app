"""Skeleton recordings: one CSV per set plus a JSON context file (design document, 3.2).

The CSV has no image size, but angles need pixels (x and y are normalized separately).
`width` and `height` are therefore required in the JSON: proposed addition to section 3.2.
"""

import csv
import json
import math
import re
from collections.abc import Sequence
from pathlib import Path
from typing import Any

from posecoach.core import LANDMARK_COUNT, Landmark, PoseFrame

REQUIRED_KEYS = (
    "subject",
    "exercise",
    "view",
    "source",
    "device",
    "fps",
    "consent",
    "width",
    "height",
)

# Same rule as app/lib/core/recording.dart: no first names in the data.
PSEUDONYM = re.compile(r"s[0-9]{2}")


def header() -> list[str]:
    return ["t"] + [f"{axis}{i}" for i in range(LANDMARK_COUNT) for axis in "xyzv"]


def write_recording(path: Path, frames: Sequence[PoseFrame], context: dict[str, Any]) -> None:
    """Write `path` (CSV) and its context next to it (same name, .json)."""
    for key in REQUIRED_KEYS:
        if key not in context:
            raise ValueError(f"missing context key: {key}")
    if context["consent"] is not True:
        raise ValueError("recording refused: consent is not true")
    if not PSEUDONYM.fullmatch(str(context["subject"])):
        raise ValueError("subject must be a pseudonym like s01")
    _check_frames(frames)
    _check_size(context)
    if (context["width"], context["height"]) != (frames[0].width, frames[0].height):
        raise ValueError("context size differs from the frame size")
    # Serialize before touching the disk, so that no CSV is left without its context.
    try:
        encoded = json.dumps(context, indent=2, allow_nan=False)
    except (TypeError, ValueError) as error:
        raise ValueError(f"context cannot be written as JSON: {error}") from error

    with path.open("w", newline="", encoding="utf-8") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(header())
        for frame in frames:
            values = [value for p in frame.landmarks for value in (p.x, p.y, p.z, p.v)]
            writer.writerow([frame.t, *values])
    path.with_suffix(".json").write_text(encoded, encoding="utf-8")


def _check_frames(frames: Sequence[PoseFrame]) -> None:
    """Refuse, before writing anything, what the reader or the app would reject."""
    if len(frames) < 2:
        raise ValueError("a recording needs at least two frames")
    first = frames[0]
    for i, frame in enumerate(frames):
        if not isinstance(frame.t, int):
            raise ValueError(f"time is not an integer at frame {i}")
        if len(frame.landmarks) != LANDMARK_COUNT:
            raise ValueError(f"frame {i} does not have {LANDMARK_COUNT} landmarks")
        if (frame.width, frame.height) != (first.width, first.height):
            raise ValueError(f"image size changes at frame {i}")
        if i > 0 and frame.t <= frames[i - 1].t:
            raise ValueError(f"time does not increase at frame {i}")
        if not all(math.isfinite(c) for p in frame.landmarks for c in (p.x, p.y, p.z, p.v)):
            raise ValueError(f"non-finite value at frame {i}")


def _check_size(context: dict[str, Any]) -> None:
    for key in ("width", "height"):
        value = context.get(key)
        if not isinstance(value, int) or value <= 0:
            raise ValueError(f"{key} must be a positive integer, got {value!r}")


def read_recording(path: Path) -> tuple[list[PoseFrame], dict[str, Any]]:
    context = json.loads(path.with_suffix(".json").read_text(encoding="utf-8"))
    with path.open(newline="", encoding="utf-8") as file:
        rows = csv.reader(file)
        if next(rows, None) != header():
            raise ValueError(f"unexpected columns in {path.name}")
        _check_size(context)
        frames = []
        for row in rows:
            where = f"{path.name}, line {rows.line_num}"
            if len(row) != len(header()):
                raise ValueError(f"{where}: {len(row)} columns instead of {len(header())}")
            try:
                t, values = int(row[0]), [float(value) for value in row[1:]]
            except ValueError as error:
                raise ValueError(f"{where}: {error}") from error
            if not all(math.isfinite(value) for value in values):
                raise ValueError(f"{where}: non-finite value")
            if frames and t <= frames[-1].t:
                raise ValueError(f"{where}: time does not increase")
            landmarks = tuple(Landmark(*values[i : i + 4]) for i in range(0, len(values), 4))
            frames.append(PoseFrame(t, landmarks, context["width"], context["height"]))
    return frames, context
