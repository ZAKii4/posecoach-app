"""Le2i fall dataset (UBFC, CC BY-NC-SA, DOI 10.25666/DATAUBFC-2024-04-09): list the archive.

The archive is one zip of 8.95 GB; `RangeFile` reads its index and single videos over HTTP.
Le2i is the TEST set of the fall detector (decision M27): never tune a threshold on it.

Usage: PYTHONPATH=lab uv run python lab/extract/le2i.py list
       PYTHONPATH=lab uv run python lab/extract/le2i.py extract   (about 1 h, a few GB free)
Extraction keeps only skeletons: each video is streamed to a temporary file, turned into a
CSV + JSON in data/external/le2i/ (with the annotated fall frames), then deleted.
"""

import collections
import re
import sys
import tempfile
import urllib.error
import urllib.request
import zipfile
from pathlib import Path, PurePosixPath

from extract.remote_zip import RangeFile, open_nested

PAGE = "https://search-data.ubfc.fr/dl_data.php?file=101"
OUT = Path("data/external/le2i")
_NUMBER = re.compile(r"\((\d+)\)")


def parse_annotation(text: str) -> tuple[int, int] | None:
    """First two lines of a Le2i annotation: fall start and end frames (1-based); 0 0 = no fall.

    Returns None for a file that does not start with two integers.
    """
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    if len(lines) < 2 or not (lines[0].isdigit() and lines[1].isdigit()):
        return None
    return int(lines[0]), int(lines[1])


def pairs(names: list[str]) -> list[tuple[str, str]]:
    """(video, annotation) members with the same number, e.g. `Videos/video (3).avi`."""
    videos, notes = {}, {}
    for name in names:
        match = _NUMBER.search(PurePosixPath(name).name)
        if match is None:
            continue
        lower = name.lower()
        if lower.endswith((".avi", ".mp4")):
            videos[match.group(1)] = name
        elif lower.endswith(".txt") and "annotation" in lower:
            notes[match.group(1)] = name
    return [(videos[k], notes[k]) for k in sorted(videos, key=int) if k in notes]


def clip_name(scene: str, video: str) -> str:
    """`Home_01.zip` + `Videos/video (3).avi` -> `home_01-03`."""
    number = int(_NUMBER.search(PurePosixPath(video).name).group(1))
    return f"{PurePosixPath(scene).stem.lower().replace(' ', '_')}-{number:02d}"


def extract(out: Path = OUT) -> int:
    """Stream, extract and delete every annotated video; already extracted clips are skipped."""
    from extract.extract_pose import DEFAULT_MODEL, extract_video
    from posecoach.recording import write_recording

    out.mkdir(parents=True, exist_ok=True)
    done = 0
    with open_archive() as archive:
        for info in archive.infolist():
            if not info.filename.endswith(".zip"):
                continue
            nested = open_nested(archive, info.filename)
            for video, note in pairs([m.filename for m in nested.infolist()]):
                name = clip_name(info.filename, video)
                if (out / f"{name}.csv").exists():
                    continue
                window = parse_annotation(nested.read(note).decode("utf-8", "replace"))
                if window is None:
                    print(f"{name}: unreadable annotation, skipped", file=sys.stderr)
                    continue
                with tempfile.TemporaryDirectory() as tmp:
                    path = Path(tmp) / PurePosixPath(video).name
                    path.write_bytes(nested.read(video))
                    frames, fps, count = extract_video(path, DEFAULT_MODEL)
                if len(frames) < 2:
                    print(f"{name}: no usable pose", file=sys.stderr)
                    continue
                context = {
                    "subject": "s00",  # actors are not identified in the dataset
                    "exercise": "fall" if window != (0, 0) else "adl",
                    "view": "unknown",
                    "source": "mediapipe",
                    "device": "le2i",
                    "fps": round(fps, 3),
                    "consent": True,  # published research dataset
                    "width": frames[0].width,
                    "height": frames[0].height,
                    "fall_frames": list(window),
                    "images": count,
                }
                write_recording(out / f"{name}.csv", frames, context)
                done += 1
                print(f"{name}: {len(frames)}/{count} images with a pose, fall frames {window}")
    print(f"{done} clips extracted into {out}")
    return 0


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args: object, **kwargs: object) -> None:
        return None


def signed_url() -> str:
    """The download page answers with a signed link valid a few minutes."""
    opener = urllib.request.build_opener(_NoRedirect)
    try:
        opener.open(PAGE, timeout=60)
    except urllib.error.HTTPError as error:
        location = error.headers.get("Location")
        if error.code in (301, 302, 303, 307) and location:
            return location
        raise
    raise ValueError("the download page did not redirect to the archive")


def open_archive() -> zipfile.ZipFile:
    return zipfile.ZipFile(RangeFile(signed_url))


def main(argv: list[str]) -> int:
    if argv == ["extract"]:
        return extract()
    if argv != ["list"]:
        print(__doc__, file=sys.stderr)
        return 2
    with open_archive() as archive:
        for info in archive.infolist():
            if not info.filename.endswith(".zip"):
                continue
            nested = open_nested(archive, info.filename)
            members = nested.infolist()
            kinds = collections.Counter(PurePosixPath(m.filename).suffix.lower() for m in members)
            videos = [m for m in members if m.filename.lower().endswith((".avi", ".mp4"))]
            print(f"{info.filename}: {len(members)} entries {dict(kinds)}, {len(videos)} videos")
            for member in members[:3]:
                print(f"    {member.file_size:>10}  {member.filename}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
