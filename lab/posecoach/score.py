"""A5: transparent composite score of one repetition, 0 to 100.

Sub-scores (each 0-100, None when not measurable):
- amplitude: lowest counting angle m between `angle_up` (0) and `angle_down` (100), linear;
- posture: 100 x max(0, 1 - `score.error_penalty` x number of errors);
- control: descent time over `score.descent_target_s`, capped at 100 (a reference, not a norm);
- regularity: the DTW score of V3 as it is;
- symmetry (front view only): 100 x max(0, 1 - |knee_l - knee_r| / `score.symmetry_scale_deg`).
Total: weighted mean of the available sub-scores with `score.weights`, renormalized; a missing
sub-score is left out, never counted as 0. Concept: docs/concepts/12-biomecanique-2d.md.
"""

from dataclasses import dataclass
from typing import Any


@dataclass(frozen=True)
class RepScore:
    amplitude: float | None
    posture: float | None
    control: float | None
    regularity: float | None
    symmetry: float | None
    total: float | None

    def parts(self) -> dict[str, float | None]:
        return {
            "amplitude": self.amplitude,
            "posture": self.posture,
            "control": self.control,
            "regularity": self.regularity,
            "symmetry": self.symmetry,
        }


def _clamp(x: float) -> float:
    return 100.0 * min(1.0, max(0.0, x))


def rep_score(
    config: dict[str, Any],
    exercise: str,
    min_angle: float | None,
    errors: int | None,
    descent_s: float | None,
    regularity: float | None,
    knee_diff: float | None,
    view: str,
) -> RepScore:
    s = config["score"]
    up, down = config[exercise]["angle_up"], config[exercise]["angle_down"]
    amplitude = None if min_angle is None else _clamp((up - min_angle) / (up - down))
    posture = None if errors is None else _clamp(1 - s["error_penalty"] * errors)
    control = None if descent_s is None else _clamp(descent_s / s["descent_target_s"])
    symmetry = (
        _clamp(1 - knee_diff / s["symmetry_scale_deg"])
        if view == "face" and knee_diff is not None
        else None
    )
    partial = RepScore(amplitude, posture, control, regularity, symmetry, None)
    weights = s["weights"]
    present = {k: v for k, v in partial.parts().items() if v is not None}
    total_weight = sum(weights[k] for k in present)
    total = sum(weights[k] * v for k, v in present.items()) / total_weight if total_weight else None
    return RepScore(amplitude, posture, control, regularity, symmetry, total)
