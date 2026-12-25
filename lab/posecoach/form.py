"""M6: posture rules applied to one repetition."""

from statistics import median
from typing import Any

from posecoach.features import Features
from posecoach.reps import ankle_px, counting_angle, torso_px


class FormChecker:
    """Closed error codes: depth, trunk, knees_in, rom_top, rom_bottom, landing_stiff.

    `view` comes from the recording context: the trunk is judged in side view ("profil"),
    the knees in front view ("face"). A rule whose measure is missing in more than
    form.max_invisible_ratio of the images is not applied.
    """

    def __init__(self, thresholds: dict[str, Any], view: str) -> None:
        self.thresholds = thresholds
        self.view = view

    def check(self, rep: list[Features], exercise: str) -> list[str]:
        limits = self.thresholds[exercise]
        errors: list[str] = []
        joint = "elbow" if exercise == "dips" else "knee"
        angle = self._series([counting_angle(f, joint) for f in rep])
        trunk = self._series([f.angles.get("trunk") for f in rep])

        if exercise == "dips" and angle:
            if min(angle) > limits["angle_down"]:
                errors.append("rom_bottom")
            elif max(angle[angle.index(min(angle)) :]) < limits["angle_up"]:
                errors.append("rom_top")
        elif angle and min(angle) > limits["angle_down"]:
            errors.append("depth")

        if self.view == "profil" and trunk and "trunk_max" in limits:
            if max(trunk) > limits["trunk_max"]:
                errors.append("trunk")

        if self.view == "face" and exercise != "dips":
            ratio = self._series([f.measures.get("knee_ankle_ratio") for f in rep])
            if ratio and min(ratio) < self.thresholds["form"]["knee_ankle_ratio_min"]:
                errors.append("knees_in")

        if exercise == "jump_squat" and self._stiff_landing(rep, limits):
            errors.append("landing_stiff")
        return errors

    def _series(self, values: list[float | None]) -> list[float]:
        """Visible values, median filtered; empty if too many are missing."""
        visible = [v for v in values if v is not None]
        hidden = len(values) - len(visible)
        if not visible or hidden > self.thresholds["form"]["max_invisible_ratio"] * len(values):
            return []
        half = self.thresholds["reps"]["median_window"] // 2
        if len(visible) <= 2 * half:
            return visible
        return [median(visible[i - half : i + half + 1]) for i in range(half, len(visible) - half)]

    def _stiff_landing(self, rep: list[Features], limits: dict[str, Any]) -> bool:
        """After the last airborne image, the knees never bend below landing_knee_min."""
        scale = torso_px(rep[-1]) if rep else 1.0  # one scale for the whole repetition
        ankles = [None if (a := ankle_px(f)) is None else a / scale for f in rep]
        ground = next((a for a in ankles if a is not None), None)
        if ground is None:
            return False
        # y grows downwards: a rising ankle has a smaller value.
        airborne = [
            i for i, a in enumerate(ankles) if a is not None and ground - a > limits["flight_rise"]
        ]
        if not airborne:
            return False
        landing = self._series([counting_angle(f, "knee") for f in rep[airborne[-1] + 1 :]])
        return bool(landing) and min(landing) > limits["landing_knee_min"]
