"""Lot 2, F5: paths of the shoulder centre and the hip centre during one repetition.

Like the bar path of velocity-based training apps (Qwik VBT, Metric VBT), without a bar: the
shoulder centre is where a bar would sit. Points are relative to the ankle centre, in torso
lengths (y downwards), so they do not depend on where the person stands nor on the distance
to the phone. Per path: horizontal = max x - min x, vertical = max y - min y, and
ratio = horizontal / vertical (0: a perfectly vertical path). No good/bad threshold is applied:
none was tuned on data. Concept: docs/vision/F5-trajectoire.md.
"""

from dataclasses import dataclass

from posecoach.reps import RepEvent

Point = tuple[float, float]


@dataclass(frozen=True)
class Path:
    points: list[Point]
    horizontal: float  # torso lengths
    vertical: float  # torso lengths
    ratio: float | None  # horizontal / vertical; None without vertical travel


@dataclass(frozen=True)
class RepPaths:
    shoulder: Path | None
    hip: Path | None


def _path(event: RepEvent, name: str) -> Path | None:
    points: list[Point] = []
    for f in event.features:
        m = f.measures
        values = (m.get(f"{name}_x"), m.get(f"{name}_y"), m.get("ankle_x"), m.get("ankle_y"))
        if any(v is None for v in values):
            continue
        x, y, ax, ay = values
        points.append((x - ax, y - ay))
    if len(points) < 2:
        return None
    xs, ys = [p[0] for p in points], [p[1] for p in points]
    horizontal, vertical = max(xs) - min(xs), max(ys) - min(ys)
    return Path(points, horizontal, vertical, horizontal / vertical if vertical > 0 else None)


def rep_paths(event: RepEvent) -> RepPaths:
    """Paths of one repetition; a frame without the point or the ankles is skipped."""
    return RepPaths(_path(event, "shoulder"), _path(event, "hip"))
