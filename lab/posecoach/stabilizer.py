"""M2 geometric normalization and M3 temporal filters."""

import math
from collections import deque

import numpy as np

from posecoach import core
from posecoach.core import Landmark, PoseFrame


def normalize(frame: PoseFrame, visibility_min: float) -> tuple[Landmark, ...] | None:
    """Center on the hip midpoint and divide by the torso length.

    Computed in pixels, so the image aspect ratio does not distort the body. z is scaled
    by the width, like x. The input frame is not modified: modules that need the vertical
    displacement in the image still read it. Visibilities are copied unchanged.

    Returns None if neither side has both its hip and its shoulder visible, if the torso
    has no length, or if any coordinate is not finite (corrupted frame).
    """
    scale = np.array([frame.width, frame.height, frame.width])
    points = np.array([(p.x, p.y, p.z) for p in frame.landmarks]) * scale
    if not np.isfinite(points).all():
        return None
    anchors = core.torso_points(
        lambda i: points[i] if frame.landmarks[i].v >= visibility_min else None
    )
    if anchors is None:
        return None
    hip, shoulder = (np.array(anchor) for anchor in anchors)
    torso = float(np.linalg.norm(shoulder[:2] - hip[:2]))
    if torso == 0:
        return None

    return tuple(
        Landmark(*(float(c) for c in (point - hip) / torso), original.v)
        for point, original in zip(points, frame.landmarks, strict=True)
    )


class MovingAverage:
    """Mean of the last `window` samples."""

    def __init__(self, window: int) -> None:
        self._values: deque[float] = deque(maxlen=window)

    def update(self, value: float | None) -> float | None:
        """A missing or non-finite sample gives None and is not stored."""
        if value is None or not math.isfinite(value):
            return None
        self._values.append(value)
        return sum(self._values) / len(self._values)


class Kalman1D:
    """Constant-velocity Kalman filter for one coordinate. State: [position, velocity].

    measurement_noise: variance R of the measured position.
    process_noise: intensity q of the random acceleration.
    """

    def __init__(self, process_noise: float, measurement_noise: float) -> None:
        self.q = process_noise
        self.r = measurement_noise
        self.reset()

    def reset(self) -> None:
        self._state: np.ndarray | None = None
        self._covariance = np.eye(2)
        self._t = 0.0

    def update(
        self, measurement: float | None, t: float, variance: float | None = None
    ) -> float | None:
        """Predict to time t (seconds), then correct.

        `variance` replaces the variance R for this measurement (low confidence: larger R).
        A missing or non-finite measurement gives None (the state is still predicted).
        A sample whose time is not finite or does not increase is ignored and gives None.
        """
        if not math.isfinite(t):
            return None
        if measurement is not None and not math.isfinite(measurement):
            measurement = None
        if self._state is None:
            if measurement is None:
                return None
            self._state = np.array([measurement, 0.0])
            self._t = t
            return measurement

        dt = t - self._t
        if not dt > 0:
            return None
        self._t = t
        transition = np.array([[1.0, dt], [0.0, 1.0]])
        noise = self.q * np.array([[dt**3 / 3, dt**2 / 2], [dt**2 / 2, dt]])
        self._state = transition @ self._state
        self._covariance = transition @ self._covariance @ transition.T + noise
        if measurement is None:
            return None

        gain = self._covariance[:, 0] / (
            self._covariance[0, 0] + (self.r if variance is None else variance)
        )
        self._state = self._state + gain * (measurement - self._state[0])
        self._covariance = self._covariance - np.outer(gain, self._covariance[0])
        return float(self._state[0])


def _alpha(cutoff: float, dt: float) -> float:
    """Smoothing factor of a first-order low-pass filter."""
    return 1 / (1 + 1 / (2 * math.pi * cutoff * dt))


class OneEuroFilter:
    """Low-pass filter whose cutoff rises with speed (Casiez et al., 2012)."""

    def __init__(self, min_cutoff: float, beta: float, d_cutoff: float) -> None:
        self.min_cutoff = min_cutoff
        self.beta = beta
        self.d_cutoff = d_cutoff
        self.reset()

    def reset(self) -> None:
        self._value: float | None = None
        self._speed = 0.0
        self._t = 0.0

    def update(self, measurement: float | None, t: float, weight: float = 1.0) -> float | None:
        """Filter one sample taken at time t (seconds).

        `weight` (0 < weight <= 1) multiplies the cutoff: a doubtful measurement (low
        visibility) moves the output less, like a larger R in the Kalman filter.
        A missing or non-finite measurement, or a time that does not increase, gives None
        and leaves the filter unchanged.
        """
        if measurement is None or not math.isfinite(measurement) or not math.isfinite(t):
            return None
        if self._value is None:
            self._value, self._t = measurement, t
            return measurement
        dt = t - self._t
        if not dt > 0:
            return None
        self._t = t
        a_speed = _alpha(self.d_cutoff, dt)
        raw_speed = (measurement - self._value) / dt
        self._speed += a_speed * (raw_speed - self._speed)
        a = _alpha(weight * (self.min_cutoff + self.beta * abs(self._speed)), dt)
        self._value += a * (measurement - self._value)
        return self._value


METHODS = ("none", "moving_average", "kalman", "one_euro")


class Stabilizer:
    """M3 / A1: smoothing of every coordinate of a PoseFrame, in image coordinates.

    The filter is `stabilizer.method` (one of METHODS). With w = max(v, floor)^2, a point the
    model is unsure about (low visibility) moves the estimate less: Kalman uses the variance
    `kalman.measurement_noise / w`, One Euro the cutoff `w * (min_cutoff + beta * |speed|)`;
    the moving average is the unweighted baseline. For every method, a point below
    `visibility_min` or with a non-finite coordinate is not filtered and its filter is dropped,
    so no old value comes back later; a non-finite point leaves as invisible (v = 0).
    A gap longer than `stabilizer.reset_gap_s` restarts every filter.
    """

    def __init__(self, config: dict) -> None:
        self.method = config["stabilizer"]["method"]
        if self.method not in METHODS:
            raise ValueError(f"stabilizer.method must be one of {METHODS}, got {self.method!r}")
        self.q = config["kalman"]["process_noise"]
        self.r = config["kalman"]["measurement_noise"]
        self.one_euro = dict(config["one_euro"])
        self.window = int(config["moving_average"]["window"])
        self.exercises = tuple(config["stabilizer"]["exercises"])
        self.floor = config["stabilizer"]["visibility_floor"]
        self.reset_gap_s = config["stabilizer"]["reset_gap_s"]
        self.visibility_min = config["visibility_min"]
        self.reset()

    def reset(self) -> None:
        self._filters: dict[tuple[int, int], Kalman1D | OneEuroFilter | MovingAverage] = {}
        self._last_t: float | None = None

    def _new(self) -> Kalman1D | OneEuroFilter | MovingAverage:
        if self.method == "kalman":
            return Kalman1D(self.q, self.r)
        if self.method == "one_euro":
            return OneEuroFilter(**self.one_euro)
        return MovingAverage(self.window)

    def _filter(self, index: int, axis: int, value: float, t: float, w: float) -> float | None:
        f = self._filters.setdefault((index, axis), self._new())
        if isinstance(f, Kalman1D):
            return f.update(value, t, self.r / w)
        if isinstance(f, OneEuroFilter):
            return f.update(value, t, w)
        return f.update(value)

    def applies_to(self, exercise: str) -> bool:
        """Smoothing is for the exercises of `stabilizer.exercises` only: a jump height is a
        flight time, and a causal filter moves the take-off and landing instants (A1)."""
        return exercise in self.exercises

    def update(self, frame: PoseFrame) -> PoseFrame:
        if self.method == "none":
            return frame
        t = frame.t / 1_000_000
        if self._last_t is not None and not 0 < t - self._last_t <= self.reset_gap_s:
            self._filters.clear()
        self._last_t = t
        smoothed = []
        for index, point in enumerate(frame.landmarks):
            coordinates = (point.x, point.y, point.z)
            if not all(math.isfinite(c) for c in coordinates) or not math.isfinite(point.v):
                self._drop(index)
                smoothed.append(Landmark(0.0, 0.0, 0.0, 0.0))
            elif not point.v >= self.visibility_min:
                self._drop(index)
                smoothed.append(point)
            else:
                w = max(point.v, self.floor) ** 2
                values = []
                for axis, value in enumerate(coordinates):
                    filtered = self._filter(index, axis, value, t, w)
                    values.append(value if filtered is None else filtered)
                smoothed.append(Landmark(*values, point.v))
        return PoseFrame(frame.t, tuple(smoothed), frame.width, frame.height, frame.quality)

    def _drop(self, index: int) -> None:
        for axis in range(3):
            self._filters.pop((index, axis), None)
