"""Measure jumps on a slow-motion video of the feet and fill the jump sheet.

Mark the last image with a foot on the ground (take-off) and the first one with a foot back on it
(landing). The take-off happens somewhere after the first and the landing somewhere before the
second, so the flight is estimated by the images in the air: images_vol = landing - takeoff - 1
(landing - takeoff would be one image too long on average). T = images_vol / fps, h = g T^2 / 8,
and one image more or less changes h by g T / (4 fps).

Use the ORIGINAL video of the iPhone (240 images/s in the file). An edited or converted copy can
hold 30 images/s: the images in the air are then no longer those of the camera. The program stops
under `slowmo.min_fps` unless --fps gives the real rate.

Run: PYTHONPATH=lab uv run python lab/data/measure_slowmo_jumps.py VIDEO --subject s01
     [--date YYYY-MM-DD] [--sheet docs/templates/releve-sauts.csv] [--first 1] [--fps 240]

Keys:  left / right  1 image     a / d or up / down  10 images     space  play / pause
       1 or t  take-off   2 or l  landing   Enter  save this jump   u  forget the marks   q  quit
The sheet is written at each Enter; the video is never copied. Delete it once measured.
"""

import argparse
import csv
import datetime
import os
import re
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import cv2
import numpy as np

from data.apply_counts import read_sheet
from posecoach.core import load_thresholds
from posecoach.jump_height import GRAVITY

ROOT = Path(__file__).resolve().parents[2]
SHEET = ROOT / "docs" / "templates" / "releve-sauts.csv"
HEADER = [
    "date", "sujet", "exercice", "vue", "faute", "saut", "images_vol", "fps_ralenti", "fichier",
    "remarque",
]  # fmt: skip
SERIES = ("sujet", "exercice", "vue", "faute", "saut")
# waitKeyEx codes of the arrows: macOS, Linux (GTK), Windows.
LEFT, RIGHT = (63234, 65361, 2424832), (63235, 65363, 2555904)
UP, DOWN = (63232, 65362, 2490368), (63233, 65364, 2621440)


def flight_images(takeoff: int, landing: int) -> int:
    """Images with both feet in the air between the two contact images."""
    images = landing - takeoff - 1
    if images < 1:
        raise ValueError("the landing must come after the take-off, with an image in the air")
    return images


def height_m(images: int, fps: float) -> float:
    """h = g T^2 / 8 with T = images / fps."""
    return GRAVITY * (images / fps) ** 2 / 8


def one_image_error_m(images: int, fps: float) -> float:
    """dh = g T / (4 fps): change of the height for one image of flight."""
    return GRAVITY * (images / fps) / (4 * fps)


def slow_fps(container: float, given: float | None, minimum: float) -> float:
    """Rate of the camera: `given`, else the one of the file if it is really slow motion."""
    if given is not None:
        if not given > 0:
            raise ValueError("--fps must be positive")
        return given
    if not container >= minimum:
        raise ValueError(
            f"the file has {container:.0f} images/s: not an original slow-motion video. "
            "Export the original, or give the camera rate with --fps if no image was dropped"
        )
    # Files say 239.7 or 240.02 depending on their time base; keep a whole rate.
    return float(round(container))


def update_sheet(path: Path, jump: dict[str, str]) -> dict[str, str] | None:
    """Write one jump; return the row it replaces when that row was already measured.

    The row of the same series and jump is filled when its date is empty or the same; otherwise a
    row is added. Every other row keeps its content and its place.
    """
    rows = read_sheet(path) if path.exists() else []
    if rows and list(rows[0]) != HEADER:
        raise ValueError(f"{path.name}: columns must be {';'.join(HEADER)}")
    same = [r for r in rows if all(r[k] == jump[k] for k in SERIES)]
    target = next((r for r in same if r["date"] == jump["date"]), None) or next(
        (r for r in same if r["date"] == ""), None
    )
    previous = None
    if target is None:
        rows.append({k: jump.get(k, "") for k in HEADER})
    else:
        previous = dict(target) if target["images_vol"] else None
        target.update({k: v for k, v in jump.items() if v != ""})
    draft = path.with_name(path.name + ".tmp")
    with draft.open("w", newline="", encoding="utf-8") as file:
        writer = csv.DictWriter(file, HEADER, delimiter=";", lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    os.replace(draft, path)  # a crash never leaves half a sheet
    return previous


@dataclass
class Marker:
    """Position in the video and marks of the current jump."""

    length: int
    fps: float
    jump: int = 1
    position: int = 0
    takeoff: int | None = None
    landing: int | None = None

    def move(self, step: int) -> None:
        self.position = min(max(self.position + step, 0), self.length - 1)

    def images(self) -> int | None:
        if self.takeoff is None or self.landing is None:
            return None
        return flight_images(self.takeoff, self.landing)

    def forget(self) -> None:
        self.takeoff = self.landing = None

    def validate(self, limits: dict[str, Any]) -> int:
        """images_vol of the marked jump; then ready for the next one."""
        images = self.images()
        if images is None:
            raise ValueError("mark the take-off (1) and the landing (2) first")
        flight = images / self.fps
        if not limits["min_flight_s"] <= flight <= limits["max_flight_s"]:
            raise ValueError(f"flight of {flight:.2f} s: not a jump, check the two marks")
        self.forget()
        self.jump += 1
        return images


def action(key: int) -> str | None:
    """Meaning of a key code of cv2.waitKeyEx."""
    for codes, name in ((LEFT, "-1"), (RIGHT, "+1"), (UP, "+10"), (DOWN, "-10")):
        if key in codes:
            return name
    letters = {
        "a": "-10", "d": "+10", " ": "play", "1": "takeoff", "t": "takeoff", "2": "landing",
        "l": "landing", "\r": "save", "\n": "save", "u": "forget", "q": "quit",
    }  # fmt: skip
    return letters.get(chr(key).lower()) if 0 <= key < 128 else None


def read_video(path: Path, width: int) -> tuple[list[np.ndarray], float]:
    """Every image as a small grey JPEG in memory: exact and instant steps, unlike a file seek."""
    video = cv2.VideoCapture(str(path))
    if not video.isOpened():
        raise ValueError(f"cannot open {path}")
    fps, images = float(video.get(cv2.CAP_PROP_FPS)), []
    while True:
        ok, frame = video.read()
        if not ok:
            break
        size = (width, round(frame.shape[0] * width / frame.shape[1]))
        grey = cv2.cvtColor(
            cv2.resize(frame, size, interpolation=cv2.INTER_AREA), cv2.COLOR_BGR2GRAY
        )
        images.append(cv2.imencode(".jpg", grey, [cv2.IMWRITE_JPEG_QUALITY, 85])[1])
    video.release()
    if not images:
        raise ValueError(f"no image in {path}")
    return images, fps


def render(image: np.ndarray, marker: Marker, subject: str, message: str) -> np.ndarray:
    """The image with a banner of text above it (OpenCV fonts have no accents)."""
    picture = cv2.cvtColor(cv2.imdecode(image, cv2.IMREAD_GRAYSCALE), cv2.COLOR_GRAY2BGR)
    banner = np.zeros((112, picture.shape[1], 3), np.uint8)
    if marker.position == marker.takeoff:
        mark = "  <- DECOLLAGE"
    elif marker.position == marker.landing:
        mark = "  <- ATTERRISSAGE"
    else:
        mark = ""
    try:
        images = marker.images()
        measure = "1 = dernier contact   2 = premier contact   Entree = valider"
        if images is not None:
            measure = (
                f"{images} images en l'air, T = {images / marker.fps:.3f} s, "
                f"h = {100 * height_m(images, marker.fps):.1f} cm "
                f"(+/- {100 * one_image_error_m(images, marker.fps):.1f} par image)"
            )
    except ValueError as error:
        measure = str(error)
    lines = (
        f"{subject}  saut {marker.jump}   image {marker.position + 1}/{marker.length}{mark}",
        f"decollage {marker.takeoff}   atterrissage {marker.landing}   {marker.fps:.0f} im/s",
        measure,
        message,
    )
    for i, line in enumerate(lines):
        color = (120, 230, 160) if i == 2 else (235, 235, 235)
        cv2.putText(banner, line, (10, 24 + 26 * i), cv2.FONT_HERSHEY_SIMPLEX, 0.5, color, 1, 16)
    return np.vstack([banner, picture])


def parse(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("video", type=Path)
    parser.add_argument("--subject", required=True)
    parser.add_argument("--date", default=datetime.date.today().isoformat())
    parser.add_argument("--sheet", type=Path, default=SHEET)
    parser.add_argument("--first", type=int, default=1, help="number of the first jump")
    parser.add_argument("--fps", type=float, help="rate of the camera if the file lost it")
    parser.add_argument("--view", default="profil")
    parser.add_argument("--fault", default="aucune")
    parser.add_argument("--rec", default="", help="recording to pair, for a series done twice")
    args = parser.parse_args(argv)
    if not re.fullmatch(r"s\d{2,}", args.subject):
        parser.error("--subject must be a pseudonym like s01")
    try:
        datetime.date.fromisoformat(args.date)
    except ValueError:
        parser.error("--date must look like 2026-12-28")
    return args


def main(argv: list[str]) -> int:
    args = parse(argv)
    limits = load_thresholds(ROOT / "config" / "thresholds.json")["slowmo"]
    try:
        print("reading the video...")
        images, container = read_video(args.video, limits["preview_width"])
        marker = Marker(len(images), slow_fps(container, args.fps, limits["min_fps"]), args.first)
    except ValueError as error:
        print(error, file=sys.stderr)
        return 1
    message, playing = "", False
    while True:
        cv2.imshow("sauts", render(images[marker.position], marker, args.subject, message))
        command = action(cv2.waitKeyEx(33 if playing else 0))
        if command == "quit":
            break
        if command is None:
            if playing:
                marker.move(1)
                playing = marker.position < marker.length - 1
            continue
        if command == "play":
            playing = not playing
        elif command in ("takeoff", "landing"):
            setattr(marker, command, marker.position)
        elif command == "forget":
            marker.forget()
        elif command == "save":
            jump = marker.jump
            try:
                count = marker.validate(limits)
                row = {
                    "date": args.date, "sujet": args.subject, "exercice": "jump_squat",
                    "vue": args.view, "faute": args.fault, "saut": str(jump),
                    "images_vol": str(count), "fps_ralenti": f"{marker.fps:g}",
                    "fichier": args.rec,
                }  # fmt: skip
                old = update_sheet(args.sheet, row)
                message = f"saut {jump} : {100 * height_m(count, marker.fps):.1f} cm enregistre"
                if old:
                    message += f" (avant : {old['images_vol']} images)"
                print(message)
            except ValueError as error:
                message = str(error)
        else:
            playing = False
            marker.move(int(command))
    cv2.destroyAllWindows()
    print(f"{args.sheet}: up to date. Delete the video once every jump is measured.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
