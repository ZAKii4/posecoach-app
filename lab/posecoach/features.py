"""M4: joint angles and angular velocities."""

import math
from dataclasses import dataclass, field

from posecoach import core
from posecoach.core import PoseFrame

Point = tuple[float, float]

# name -> (first end, vertex, second end), as BlazePose indices
JOINTS = {
    "knee_l": (23, 25, 27),
    "knee_r": (24, 26, 28),
    "hip_l": (11, 23, 25),
    "hip_r": (12, 24, 26),
    "elbow_l": (11, 13, 15),
    "elbow_r": (12, 14, 16),
    "shoulder_l": (13, 11, 23),
    "shoulder_r": (14, 12, 24),
}


@dataclass(frozen=True)
class Features:
    t: int  # microseconds
    angles: dict[str, float | None]  # degrees
    velocities: dict[str, float | None]  # degrees per second
    # Positions (x, y downwards) in torso lengths, speeds in torsos/s, knee/ankle gap ratio.
    measures: dict[str, float | None] = field(default_factory=dict)


def joint_angle(a: Point, b: Point, c: Point) -> float | None:
    """Angle ABC in degrees, in [0, 180]. None if a segment has no length or is not finite."""
    u = (a[0] - b[0], a[1] - b[1])
    w = (c[0] - b[0], c[1] - b[1])
    norms = math.hypot(*u) * math.hypot(*w)
    if norms == 0 or not math.isfinite(norms):
        return None
    cosine = (u[0] * w[0] + u[1] * w[1]) / norms
    return math.degrees(math.acos(max(-1.0, min(1.0, cosine))))


def trunk_angle(hip: Point, shoulder: Point) -> float | None:
    """Angle between the hip-to-shoulder segment and the upward vertical."""
    return joint_angle(shoulder, hip, (hip[0], hip[1] - 1))


class FeatureExtractor:
    """Frame-by-frame angles (2D, in pixels) and finite-difference velocities."""

    def __init__(self, visibility_min: float) -> None:
        self.visibility_min = visibility_min
        self.reset()

    def reset(self) -> None:
        self._previous: Features | None = None
        self._torso = 0.0  # longest torso seen: close to the standing length

    @property
    def torso_length(self) -> float:
        """Longest torso seen so far in pixels (0 before the first one), like the Dart getter."""
        return self._torso

    def process(self, frame: PoseFrame) -> Features:
        def pixel(index: int) -> Point | None:
            point = frame.landmarks[index]
            # `not >=` rather than `<`: a NaN visibility must not count as visible.
            if not point.v >= self.visibility_min:
                return None
            return (point.x * frame.width, point.y * frame.height)

        angles: dict[str, float | None] = {}
        for name, indices in JOINTS.items():
            points = [pixel(i) for i in indices]
            angles[name] = None if None in points else joint_angle(*points)
        angles["trunk"] = self._trunk(pixel)
        for side, (knee, ankle) in (("l", (25, 27)), ("r", (26, 28))):
            k, a = pixel(knee), pixel(ankle)
            # Shin tilt from vertical: a proxy of ankle dorsiflexion (lot 3, mobility test).
            angles[f"shin_{side}"] = None if k is None or a is None else trunk_angle(a, k)

        velocities: dict[str, float | None] = dict.fromkeys(angles)
        previous = self._previous
        if previous is not None and frame.t > previous.t:
            seconds = (frame.t - previous.t) / 1_000_000
            for name, angle in angles.items():
                before = previous.angles[name]
                if angle is not None and before is not None:
                    velocities[name] = (angle - before) / seconds

        features = Features(frame.t, angles, velocities, self._measures(pixel, frame.t))
        # A late frame must not become the reference of the next velocity.
        if previous is None or frame.t > previous.t:
            self._previous = features
        return features

    def _measures(self, pixel, t: int) -> dict[str, float | None]:
        torso = core.torso_points(pixel)
        if torso is not None:
            self._torso = max(self._torso, math.dist(*torso))
        ankles = [pixel(i) for i in (core.LEFT_ANKLE, core.RIGHT_ANKLE)]
        knees = [pixel(i) for i in (core.LEFT_KNEE, core.RIGHT_KNEE)]
        measures: dict[str, float | None] = dict.fromkeys(
            (
                "hip_y",
                "shoulder_y",
                "ankle_y",
                "hip_vy",
                "shoulder_vy",
                "knee_ankle_ratio",
                "hip_x",
                "shoulder_x",
                "ankle_x",
                "wrist_shoulder",
                "torso_px",
            )
        )
        if None not in ankles and None not in knees:
            gap = abs(ankles[0][0] - ankles[1][0])
            if gap > 0:
                measures["knee_ankle_ratio"] = abs(knees[0][0] - knees[1][0]) / gap
        if self._torso == 0:
            return measures
        measures["torso_px"] = self._torso
        visible = [a for a in ankles if a is not None]
        if visible:
            measures["ankle_x"] = sum(a[0] for a in visible) / len(visible) / self._torso
            measures["ankle_y"] = sum(a[1] for a in visible) / len(visible) / self._torso
        if torso is None:
            return measures
        wrists = [w for w in (pixel(core.LEFT_WRIST), pixel(core.RIGHT_WRIST)) if w is not None]
        if wrists:
            # Lot 3, chair stand test: arms crossed on the chest keep the wrists near the shoulders.
            gaps = [math.dist(w, torso[1]) for w in wrists]
            measures["wrist_shoulder"] = sum(gaps) / len(gaps) / self._torso
        measures["hip_x"] = torso[0][0] / self._torso
        measures["shoulder_x"] = torso[1][0] / self._torso
        measures["hip_y"] = torso[0][1] / self._torso
        measures["shoulder_y"] = torso[1][1] / self._torso
        previous = self._previous
        if previous is not None and t > previous.t:
            seconds = (t - previous.t) / 1_000_000
            for name in ("hip", "shoulder"):
                before = previous.measures.get(f"{name}_y")
                if before is not None:
                    measures[f"{name}_vy"] = (measures[f"{name}_y"] - before) / seconds
        return measures

    @staticmethod
    def _trunk(pixel) -> float | None:
        torso = core.torso_points(pixel)
        return None if torso is None else trunk_angle(*torso)
