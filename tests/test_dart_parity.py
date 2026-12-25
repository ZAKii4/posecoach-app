"""The CSV written by the app must be readable by the lab (same fixture as the Dart test)."""

from pathlib import Path

from posecoach.recording import read_recording

FIXTURE = Path(__file__).resolve().parents[1] / "app" / "test" / "fixtures" / "dart_recording.csv"


def test_lab_reads_a_recording_written_by_the_app() -> None:
    frames, context = read_recording(FIXTURE)

    assert [frame.t for frame in frames] == [0, 40000, 80000]
    assert (frames[0].width, frames[0].height) == (480, 640)
    assert frames[0].landmarks[23].x == 0.23
    assert frames[0].landmarks[23].z == -0.25
    assert context["fps"] == 25.0
    assert context["consent"] is True
