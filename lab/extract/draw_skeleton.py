"""Redraw a recorded skeleton on its video, to check the alignment by eye.

Usage: uv run python lab/extract/draw_skeleton.py VIDEO REC.csv --out check.png [--right-half]
The output is an image of the frame at `--at` (fraction of the recording).
"""

import argparse
import sys
from pathlib import Path

import cv2
import numpy as np
from mediapipe.tasks.python import vision

from extract.extract_pose import crop_right_half
from posecoach.core import PoseFrame
from posecoach.recording import read_recording

CONNECTIONS = [(c.start, c.end) for c in vision.PoseLandmarksConnections.POSE_LANDMARKS]


def draw(image: np.ndarray, frame: PoseFrame, visibility_min: float) -> np.ndarray:
    """Draw the visible points and bones on a copy of the image."""
    out = image.copy()
    height, width = out.shape[:2]
    pixels = [(round(p.x * width), round(p.y * height)) for p in frame.landmarks]
    seen = [p.v >= visibility_min for p in frame.landmarks]
    for a, b in CONNECTIONS:
        if seen[a] and seen[b]:
            cv2.line(out, pixels[a], pixels[b], (0, 255, 0), 2)
    for point, ok in zip(pixels, seen, strict=True):
        if ok:
            cv2.circle(out, point, 2, (0, 0, 255), -1)
    return out


def main(argv: list[str]) -> int:
    from posecoach.core import load_thresholds

    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("video", type=Path)
    parser.add_argument("recording", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--at", type=float, default=0.5)
    parser.add_argument("--right-half", action="store_true")
    args = parser.parse_args(argv)

    frames, context = read_recording(args.recording)
    frame = frames[min(int(args.at * len(frames)), len(frames) - 1)]
    capture = cv2.VideoCapture(str(args.video))
    capture.set(cv2.CAP_PROP_POS_FRAMES, round(frame.t * context["fps"] / 1_000_000))
    ok, image = capture.read()
    capture.release()
    if not ok:
        print("cannot read the image", file=sys.stderr)
        return 1
    if args.right_half:
        image = crop_right_half(image)
    visibility_min = load_thresholds(Path("config/thresholds.json"))["visibility_min"]
    cv2.imwrite(str(args.out), draw(image, frame, visibility_min))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
