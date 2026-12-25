"""Annotation files (design document, 3.3): repetitions and events.

Repetitions: `rec_id, rep_index, start_t, end_t, errors, score_a1, score_a2`, errors being
closed codes separated by `|`, scores from 0 to 100 (an annotator may leave a score empty).
Events (falls and daily activities): `rec_id, event, start_t, end_t`.
Times are microseconds, like the recordings.
"""

import csv
from dataclasses import dataclass
from pathlib import Path

ERROR_CODES = ("depth", "trunk", "knees_in", "rom_top", "rom_bottom", "landing_stiff")
EVENTS = ("fall", "sit", "lie_down", "bend")
REP_HEADER = ["rec_id", "rep_index", "start_t", "end_t", "errors", "score_a1", "score_a2"]
EVENT_HEADER = ["rec_id", "event", "start_t", "end_t"]


@dataclass(frozen=True)
class RepAnnotation:
    rec_id: str
    rep_index: int
    start_t: int
    end_t: int
    errors: tuple[str, ...]
    scores: tuple[float | None, float | None]


@dataclass(frozen=True)
class EventAnnotation:
    rec_id: str
    event: str
    start_t: int
    end_t: int


def _rows(path: Path, header: list[str]) -> list[dict[str, str]]:
    with path.open(newline="", encoding="utf-8") as file:
        reader = csv.DictReader(file)
        if reader.fieldnames != header:
            raise ValueError(f"{path.name}: columns must be {','.join(header)}")
        return list(reader)


def _score(text: str) -> float | None:
    return float(text) if text.strip() else None


def read_rep_annotations(path: Path) -> list[RepAnnotation]:
    return [
        RepAnnotation(
            row["rec_id"],
            int(row["rep_index"]),
            int(row["start_t"]),
            int(row["end_t"]),
            tuple(code for code in row["errors"].split("|") if code),
            (_score(row["score_a1"]), _score(row["score_a2"])),
        )
        for row in _rows(path, REP_HEADER)
    ]


def read_event_annotations(path: Path) -> list[EventAnnotation]:
    return [
        EventAnnotation(row["rec_id"], row["event"], int(row["start_t"]), int(row["end_t"]))
        for row in _rows(path, EVENT_HEADER)
    ]


def _interval_errors(
    where: str, start: int, end: int, duration_us: int, previous_end: int | None
) -> list[str]:
    errors = []
    if not 0 <= start < end:
        errors.append(f"{where}: start_t must be before end_t")
    if end > duration_us:
        errors.append(f"{where}: ends after the end of the recording")
    if previous_end is not None and start < previous_end:
        errors.append(f"{where}: overlaps the previous one")
    return errors


def validate_rep_annotations(path: Path, rec_id: str, duration_us: int) -> list[str]:
    """Problems of a repetition file; an empty list means it is accepted."""
    try:
        annotations = read_rep_annotations(path)
    except (OSError, ValueError, KeyError) as error:
        return [str(error)]
    errors: list[str] = []
    previous_end = None
    for position, note in enumerate(annotations, start=1):
        where = f"repetition {position}"
        if note.rec_id != rec_id:
            errors.append(f"{where}: rec_id {note.rec_id!r} is not {rec_id!r}")
        if note.rep_index != position:
            errors.append(f"{where}: rep_index must be {position}, got {note.rep_index}")
        errors += _interval_errors(where, note.start_t, note.end_t, duration_us, previous_end)
        previous_end = note.end_t
        errors += [
            f"{where}: unknown error code {code!r}"
            for code in note.errors
            if code not in ERROR_CODES
        ]
        errors += [
            f"{where}: score {score} is outside [0, 100]"
            for score in note.scores
            if score is not None and not 0 <= score <= 100
        ]
    return errors


def validate_event_annotations(path: Path, rec_id: str, duration_us: int) -> list[str]:
    """Problems of an event file (events of different kinds may overlap)."""
    try:
        events = read_event_annotations(path)
    except (OSError, ValueError, KeyError) as error:
        return [str(error)]
    errors: list[str] = []
    for position, event in enumerate(events, start=1):
        where = f"event {position}"
        if event.rec_id != rec_id:
            errors.append(f"{where}: rec_id {event.rec_id!r} is not {rec_id!r}")
        if event.event not in EVENTS:
            errors.append(f"{where}: unknown event {event.event!r}")
        errors += _interval_errors(where, event.start_t, event.end_t, duration_us, None)
    return errors
