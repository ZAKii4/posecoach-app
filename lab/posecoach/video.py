"""Step 1: read a video or the webcam, convert to gray, downscale, measure FPS.

Usage: uv run python -m posecoach.video [VIDEO_PATH]   (webcam if omitted, `q` quits)
"""

import sys
import time
from collections import deque

import cv2
import numpy as np

ANALYSIS_WIDTH, ANALYSIS_HEIGHT = 160, 120  # GrayImage size (design document, section 4)
# Luminance weights (ITU-R BT.601) in OpenCV channel order: blue, green, red.
BGR_WEIGHTS = np.array([0.114, 0.587, 0.299])


def to_gray(image_bgr: np.ndarray) -> np.ndarray:
    """Weighted sum of the three channels, rounded to uint8."""
    return np.rint(image_bgr @ BGR_WEIGHTS).astype(np.uint8)


def downscale(gray: np.ndarray, width: int, height: int) -> np.ndarray:
    """Resize by averaging pixel areas (limits aliasing)."""
    return cv2.resize(gray, (width, height), interpolation=cv2.INTER_AREA)


def frame_size_bytes(width: int, height: int, channels: int) -> int:
    """Raw size of an 8-bit image."""
    return width * height * channels


class FpsMeter:
    """Frames per second over a sliding window of timestamps (seconds)."""

    def __init__(self, window: int = 30) -> None:
        self._times: deque[float] = deque(maxlen=window + 1)

    def tick(self, now: float) -> float | None:
        self._times.append(now)
        if len(self._times) < 2 or self._times[-1] <= self._times[0]:
            return None
        return (len(self._times) - 1) / (self._times[-1] - self._times[0])


def main(argv: list[str]) -> int:
    source: str | int = argv[0] if argv else 0
    capture = cv2.VideoCapture(source)
    if not capture.isOpened():
        print(f"cannot open video source: {source}", file=sys.stderr)
        return 1

    meter = FpsMeter()
    fps = None
    while True:
        ok, frame = capture.read()
        if not ok:
            break
        small = downscale(to_gray(frame), ANALYSIS_WIDTH, ANALYSIS_HEIGHT)
        fps = meter.tick(time.perf_counter())
        label = f"{fps:.1f} fps" if fps else "..."
        cv2.putText(frame, label, (10, 30), cv2.FONT_HERSHEY_SIMPLEX, 1, (0, 255, 0), 2)
        cv2.imshow("video", frame)
        cv2.imshow("gray 160x120", small)
        if cv2.waitKey(1) & 0xFF == ord("q"):
            break

    capture.release()
    cv2.destroyAllWindows()
    print(f"last measured fps: {fps:.1f}" if fps else "not enough frames to measure fps")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
