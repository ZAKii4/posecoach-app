"""Tempo and range of motion of one repetition (lot 1, F2).

On the counting angle (knee, or elbow for dips), with lo its minimum and the band
[lo, lo + tempo.bottom_band_deg]:
- descent: from the highest point before the band to the first sample in the band;
- bottom: from the first to the last sample in the band (the pause);
- ascent: from the last sample in the band to the highest point after it;
- range: highest of the two tops minus lo.
The three phases add up to the time between the two tops. Invisible frames are skipped.
Concept: docs/vision/F2-tempo-amplitude.md.
"""

from dataclasses import dataclass
from typing import Any

from posecoach.reps import COUNTING_JOINT, RepEvent, counting_angle

TEMPO_JOINT = {**COUNTING_JOINT, "jump_squat": "knee"}


@dataclass(frozen=True)
class RepTempo:
    descent_s: float
    bottom_s: float
    ascent_s: float
    min_angle: float  # degrees
    range_deg: float  # degrees


def rep_tempo(event: RepEvent, exercise: str, config: dict[str, Any]) -> RepTempo | None:
    """None for an unknown exercise or fewer than two visible samples."""
    joint = TEMPO_JOINT.get(exercise)
    if joint is None:
        return None
    samples = [(f.t, a) for f in event.features if (a := counting_angle(f, joint)) is not None]
    return tempo_of_samples(samples, float(config["tempo"]["bottom_band_deg"]))


def tempo_of_samples(samples: list[tuple[int, float]], band_deg: float) -> RepTempo | None:
    """Tempo of (time in microseconds, angle) samples of one repetition (D5 reuses it on
    smoothed angles); None with fewer than two samples."""
    if len(samples) < 2:
        return None
    angles = [a for _, a in samples]
    low = min(angles)
    band = low + band_deg
    inside = [i for i, a in enumerate(angles) if a <= band]
    first, last = inside[0], inside[-1]
    top_before = max(range(first + 1), key=lambda i: angles[i])
    top_after = max(range(last, len(angles)), key=lambda i: angles[i])

    def seconds(a: int, b: int) -> float:
        return (samples[b][0] - samples[a][0]) / 1e6

    return RepTempo(
        descent_s=seconds(top_before, first),
        bottom_s=seconds(first, last),
        ascent_s=seconds(last, top_after),
        min_angle=low,
        range_deg=max(angles[top_before], angles[top_after]) - low,
    )
