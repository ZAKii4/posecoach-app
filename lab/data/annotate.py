"""Annotate repetitions on a replayed skeleton and the angle curve (no video needed).

Usage: uv run python lab/data/annotate.py REC.csv --annotator 1 [--out FILE]

Keys:  space play/pause   a / d step 1 image   A / D step 10 images
       s start of a repetition   e end (saves the repetition)   1-6 toggle an error code
       [ ] score -5 / +5 (your column)   u undo the last repetition   w write   q quit

Warning: judging posture on the skeleton the model produced is circular. For posture, the
reference is the scripted fault of the shooting plan; use this tool for boundaries, counts
and scores.
"""

import argparse
import sys
from dataclasses import replace
from pathlib import Path

import cv2
import numpy as np

from data.annotations import (
    ERROR_CODES,
    REP_HEADER,
    RepAnnotation,
    read_rep_annotations,
    validate_rep_annotations,
)
from posecoach.core import PoseFrame, load_thresholds
from posecoach.features import FeatureExtractor
from posecoach.recording import read_recording
from posecoach.reps import counting_angle

BONES = [
    (11, 12), (11, 13), (13, 15), (12, 14), (14, 16), (11, 23), (12, 24), (23, 24),
    (23, 25), (25, 27), (24, 26), (26, 28),
]  # fmt: skip
SCORE_STEP = 5.0
NEUTRAL_SCORE = 50.0


class Annotator:
    """Position in the recording, repetition being marked, repetitions already marked."""

    def __init__(self, rec_id: str, frames: list[PoseFrame], annotator: int) -> None:
        if annotator not in (1, 2):
            raise ValueError("annotator must be 1 or 2")
        self.rec_id = rec_id
        self.frames = frames
        self.annotator = annotator
        self.position = 0
        self.reps: list[RepAnnotation] = []
        self._start: int | None = None
        self._errors: list[str] = []
        self._score: float | None = None
        self._selected: int | None = None

    @classmethod
    def resume(
        cls, path: Path, rec_id: str, frames: list[PoseFrame], annotator: int
    ) -> "Annotator":
        tool = cls(rec_id, frames, annotator)
        if path.exists():
            tool.reps = read_rep_annotations(path)
        return tool

    @property
    def now(self) -> int:
        return self.frames[self.position].t

    @property
    def pending_start(self) -> int | None:
        return self._start

    @property
    def pending_errors(self) -> tuple[str, ...]:
        return tuple(self._errors)

    def seek(self, position: int) -> None:
        self.position = max(0, min(position, len(self.frames) - 1))

    def mark_start(self) -> None:
        self._start, self._errors, self._score = self.now, [], None
        self._selected = None

    def toggle_error(self, code: str) -> None:
        if code not in ERROR_CODES:
            raise ValueError(f"unknown error code: {code}")
        if code in self._errors:
            self._errors.remove(code)
        else:
            self._errors.append(code)

    def adjust_score(self, delta: float) -> None:
        """Change the score of the repetition being marked, or of the selected one."""
        if self._selected is not None:
            rep = self.reps[self._selected]
            scores = list(rep.scores)
            scores[self.annotator - 1] = self._clip(scores[self.annotator - 1], delta)
            self.reps[self._selected] = replace(rep, scores=(scores[0], scores[1]))
        else:
            self._score = self._clip(self._score, delta)

    @staticmethod
    def _clip(score: float | None, delta: float) -> float:
        """The first press sets the neutral score 50; the next ones move it by `delta`."""
        if score is None:
            return NEUTRAL_SCORE
        return max(0.0, min(100.0, score + delta))

    def select(self, index: int | None) -> None:
        self._selected = index

    def mark_end(self) -> None:
        if self._start is None:
            raise ValueError("mark the start of the repetition first")
        if self.now <= self._start:
            raise ValueError("the end must be after the start")
        scores: list[float | None] = [None, None]
        scores[self.annotator - 1] = self._score
        self.reps.append(
            RepAnnotation(
                self.rec_id, len(self.reps) + 1, self._start, self.now,
                tuple(self._errors), (scores[0], scores[1]),
            )
        )  # fmt: skip
        self._start, self._errors, self._score = None, [], None

    def undo(self) -> None:
        if self.reps:
            self.reps.pop()
        self._selected = None

    def save(self, path: Path) -> list[str]:
        """Write the file; returns the problems found (the file is written anyway)."""
        lines = [",".join(REP_HEADER)]
        for rep in self.reps:
            score = [("" if s is None else f"{s:g}") for s in rep.scores]
            lines.append(
                f"{rep.rec_id},{rep.rep_index},{rep.start_t},{rep.end_t},"
                f"{'|'.join(rep.errors)},{score[0]},{score[1]}"
            )
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        return validate_rep_annotations(path, self.rec_id, self.frames[-1].t)


def render(tool: Annotator, angles: list[float | None], size: int = 560) -> np.ndarray:
    """Skeleton of the current image above the angle curve with the marked repetitions."""
    canvas = np.zeros((size + 200, size, 3), np.uint8)
    frame = tool.frames[tool.position]
    scale = size / max(frame.width, frame.height)
    ox = (size - frame.width * scale) / 2
    points = [
        (int(ox + p.x * frame.width * scale), int(p.y * frame.height * scale))
        for p in frame.landmarks
    ]
    for a, b in BONES:
        cv2.line(canvas, points[a], points[b], (0, 200, 0), 2)
    for point in points[11:]:
        cv2.circle(canvas, point, 3, (0, 0, 255), -1)

    top, height, count = size + 10, 180, len(tool.frames)
    x_of = lambda i: int(i * (size - 1) / max(count - 1, 1))  # noqa: E731
    times = [f.t for f in tool.frames]

    def index_of(t: int) -> int:
        return int(np.searchsorted(times, t))

    for rep in tool.reps:
        cv2.rectangle(
            canvas, (x_of(index_of(rep.start_t)), top), (x_of(index_of(rep.end_t)), top + height),
            (70, 50, 20), -1,
        )  # fmt: skip
    visible = [a for a in angles if a is not None]
    if visible:
        low, high = min(visible), max(visible)
        y_of = lambda a: int(top + height - (a - low) / max(high - low, 1e-9) * (height - 10) - 5)  # noqa: E731
        last = None
        for i, a in enumerate(angles):
            current = None if a is None else (x_of(i), y_of(a))
            if last is not None and current is not None:
                cv2.line(canvas, last, current, (255, 200, 0), 1)
            last = current
    cv2.line(
        canvas, (x_of(tool.position), top), (x_of(tool.position), top + height), (255, 255, 255), 1
    )
    state = "START" if tool.pending_start is not None else "-"
    text = f"{tool.now / 1e6:.2f}s  reps {len(tool.reps)}  {state}  {'|'.join(tool.pending_errors)}"
    cv2.putText(canvas, text, (8, 20), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (255, 255, 255), 1)
    return canvas


def angle_series(
    frames: list[PoseFrame], exercise: str, visibility_min: float
) -> list[float | None]:
    joint = "elbow" if exercise == "dips" else "knee"
    extractor = FeatureExtractor(visibility_min)
    return [counting_angle(extractor.process(frame), joint) for frame in frames]


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("recording", type=Path)
    parser.add_argument("--annotator", type=int, choices=(1, 2), required=True)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args(argv)

    frames, context = read_recording(args.recording)
    out = args.out or args.recording.with_name(args.recording.stem + "_annotations.csv")
    tool = Annotator.resume(out, args.recording.stem, frames, args.annotator)
    angles = angle_series(
        frames,
        context["exercise"],
        load_thresholds(Path("config/thresholds.json"))["visibility_min"],
    )
    codes = {ord(str(i + 1)): code for i, code in enumerate(ERROR_CODES)}
    playing = False
    while True:
        cv2.imshow("annotate", render(tool, angles))
        key = cv2.waitKey(33 if playing else 0) & 0xFF
        try:
            if key == ord("q"):
                break
            elif key == ord(" "):
                playing = not playing
            elif key in (ord("a"), ord("d"), ord("A"), ord("D")):
                tool.seek(
                    tool.position + (1 if chr(key).lower() == "d" else -1) * (10 if key < 97 else 1)
                )
            elif key == ord("s"):
                tool.mark_start()
            elif key == ord("e"):
                tool.mark_end()
            elif key in codes:
                tool.toggle_error(codes[key])
            elif key == ord("["):
                tool.adjust_score(-SCORE_STEP)
            elif key == ord("]"):
                tool.adjust_score(SCORE_STEP)
            elif key == ord("u"):
                tool.undo()
            elif key == ord("w"):
                print("\n".join(tool.save(out)) or f"saved {out}")
            elif playing and key == 255:
                tool.seek(tool.position + 1)
                playing = tool.position < len(frames) - 1
        except ValueError as error:
            print(error, file=sys.stderr)
    problems = tool.save(out)
    print("\n".join(problems) if problems else f"saved {out}")
    cv2.destroyAllWindows()
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
