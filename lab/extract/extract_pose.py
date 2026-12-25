"""Video -> skeleton recording (CSV + JSON) with MediaPipe BlazePose.

Usage:
    uv run python lab/extract/extract_pose.py VIDEO --out rec.csv \
        --subject s01 --exercise squat --view profil [--right-half]

Images without a detected person are not written: the gap shows in `t`.
"""

import argparse
import math
import sys
from collections.abc import Sequence
from pathlib import Path
from typing import Any

import cv2
import mediapipe as mp
import numpy as np
from mediapipe.tasks.python import BaseOptions, vision

from posecoach.core import LANDMARK_COUNT, Landmark, PoseFrame
from posecoach.recording import write_recording

DEFAULT_MODEL = Path("data/raw/models/pose_landmarker_full.task")


def crop_right_half(image: np.ndarray) -> np.ndarray:
    """URFD videos hold the depth map on the left and the colour image on the right."""
    return image[:, image.shape[1] // 2 :]


def to_pose_frame(points: Sequence[Any], t_us: int, width: int, height: int) -> PoseFrame | None:
    """Convert MediaPipe landmarks; None if incomplete or non-finite."""
    landmarks = tuple(Landmark(p.x, p.y, p.z, p.visibility) for p in points)
    finite = all(math.isfinite(c) for p in landmarks for c in (p.x, p.y, p.z, p.v))
    if len(landmarks) != LANDMARK_COUNT or not finite:
        return None
    return PoseFrame(t_us, landmarks, width, height)


def extract_video(
    video: Path, model: Path, right_half: bool = False
) -> tuple[list[PoseFrame], float, int]:
    """Return the skeletons, the frame rate of the video and its number of images."""
    capture = cv2.VideoCapture(str(video))
    if not capture.isOpened():
        raise ValueError(f"cannot open video: {video}")
    fps = capture.get(cv2.CAP_PROP_FPS)
    if not fps > 0:
        raise ValueError(f"unknown frame rate: {video}")

    options = vision.PoseLandmarkerOptions(
        base_options=BaseOptions(model_asset_path=str(model)),
        running_mode=vision.RunningMode.VIDEO,
        num_poses=1,
    )
    frames: list[PoseFrame] = []
    count = 0
    with vision.PoseLandmarker.create_from_options(options) as landmarker:
        while True:
            ok, image = capture.read()
            if not ok:
                break
            if right_half:
                image = crop_right_half(image)
            t_us = round(count * 1_000_000 / fps)
            rgb = mp.Image(
                image_format=mp.ImageFormat.SRGB,
                data=cv2.cvtColor(image, cv2.COLOR_BGR2RGB),
            )
            result = landmarker.detect_for_video(rgb, t_us // 1000)
            count += 1
            if result.pose_landmarks:
                height, width = image.shape[:2]
                frame = to_pose_frame(result.pose_landmarks[0], t_us, width, height)
                if frame is not None:
                    frames.append(frame)
    capture.release()
    return frames, fps, count


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("video", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--subject", required=True, help="pseudonym like s01")
    parser.add_argument("--exercise", required=True)
    parser.add_argument("--view", required=True)
    parser.add_argument("--device", default="unknown")
    parser.add_argument("--model", type=Path, default=DEFAULT_MODEL)
    parser.add_argument("--right-half", action="store_true")
    args = parser.parse_args(argv)

    frames, fps, count = extract_video(args.video, args.model, args.right_half)
    if not frames:
        print(f"no person detected in {args.video}", file=sys.stderr)
        return 1
    context = {
        "subject": args.subject,
        "exercise": args.exercise,
        "view": args.view,
        "source": "mediapipe",
        "device": args.device,
        "fps": round(fps, 3),
        "consent": True,
        "width": frames[0].width,
        "height": frames[0].height,
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    write_recording(args.out, frames, context)
    print(f"{args.out}: {len(frames)}/{count} images with a pose")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
