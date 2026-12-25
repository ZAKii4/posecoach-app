"""Download URFD (camera 0) and extract every sequence. Run: make data

Source: https://fenix.ur.edu.pl/~mkepski/ds/uf.html, CC BY-NC-SA 4.0, academic use.
Cite Kwolek and Kepski (2014). Files stay out of Git.
"""

import csv
import sys
import urllib.request
from pathlib import Path

from extract.disk import require_free
from extract.extract_pose import DEFAULT_MODEL, extract_video
from posecoach.recording import write_recording

BASE_URL = "https://fenix.ur.edu.pl/~mkepski/ds/data/"
MODEL_URL = (
    "https://storage.googleapis.com/mediapipe-models/pose_landmarker/"
    "pose_landmarker_full/float16/latest/pose_landmarker_full.task"
)
RAW = Path("data/raw/urfd")
OUT = Path("data/external/urfd")
SEQUENCES = [f"fall-{i:02d}" for i in range(1, 31)] + [f"adl-{i:02d}" for i in range(1, 41)]
LABELS = ["urfall-cam0-falls.csv", "urfall-cam0-adls.csv"]


def download(url: str, path: Path) -> None:
    """Fetch `url` once; an interrupted download leaves no file behind."""
    if path.exists():
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    partial = path.with_name(path.name + ".part")
    urllib.request.urlretrieve(url, partial)
    partial.rename(path)


def main() -> int:
    require_free(RAW, needed=150_000_000)  # 70 videos (about 100 MB), the model, the CSV
    download(MODEL_URL, DEFAULT_MODEL)
    for name in LABELS:
        download(BASE_URL + name, RAW / name)
    OUT.mkdir(parents=True, exist_ok=True)
    rows = []
    for name in SEQUENCES:
        video = RAW / f"{name}-cam0.mp4"
        download(BASE_URL + video.name, video)
        frames, fps, count = extract_video(video, DEFAULT_MODEL, right_half=True)
        rows.append([name, count, len(frames)])
        if len(frames) < 2:
            print(f"{name}: no usable pose", file=sys.stderr)
            continue
        context = {
            "subject": "s00",  # the dataset does not say who plays which sequence
            "exercise": "fall" if name.startswith("fall") else "adl",
            "view": "unknown",
            "source": "mediapipe",
            "device": "urfd-cam0",
            "fps": round(fps, 3),
            "consent": True,  # published research dataset
            "width": frames[0].width,
            "height": frames[0].height,
        }
        write_recording(OUT / f"{name}.csv", frames, context)
    with (OUT / "coverage.txt").open("w", newline="", encoding="utf-8") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerows([["sequence", "images", "with_pose"], *rows])
    total, found = sum(r[1] for r in rows), sum(r[2] for r in rows)
    print(f"{len(rows)} sequences, {found}/{total} images with a pose")
    return 0


if __name__ == "__main__":
    sys.exit(main())
