"""Read one member of a big zip over HTTP without downloading the whole archive."""

import io
import re
import threading
import zipfile
from collections.abc import Iterator
from http.server import BaseHTTPRequestHandler, HTTPServer

import pytest

from extract.remote_zip import RangeFile


def make_zip() -> bytes:
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_STORED) as archive:
        archive.writestr("scene1/video (1).avi", b"A" * 3_000_000)
        archive.writestr("scene1/video (2).avi", b"B" * 3_000_000)
        archive.writestr("notes.txt", b"hello")
    return buffer.getvalue()


@pytest.fixture
def server() -> Iterator[dict]:
    state = {"data": make_zip(), "sent": 0, "expired": False, "resolves": 0}

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args: object) -> None:
            pass

        def do_GET(self) -> None:  # noqa: N802
            if state["expired"]:
                state["expired"] = False
                self.send_response(403)
                self.end_headers()
                return
            data = state["data"]
            start, end = 0, len(data) - 1
            if match := re.fullmatch(r"bytes=(\d+)-(\d*)", self.headers.get("Range", "")):
                start = int(match.group(1))
                end = min(int(match.group(2) or end), end)
            body = data[start : end + 1]
            state["sent"] += len(body)
            self.send_response(206)
            self.send_header("Content-Range", f"bytes {start}-{end}/{len(data)}")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    httpd = HTTPServer(("127.0.0.1", 0), Handler)
    state["url"] = f"http://127.0.0.1:{httpd.server_port}/f.zip"
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    yield state
    httpd.shutdown()


def test_one_member_is_read_without_the_whole_archive(server: dict) -> None:
    remote = RangeFile(lambda: server["url"])
    with zipfile.ZipFile(remote) as archive:
        assert archive.namelist() == ["scene1/video (1).avi", "scene1/video (2).avi", "notes.txt"]
        assert archive.read("notes.txt") == b"hello"
    assert server["sent"] < len(server["data"]) / 10


def test_a_large_member_is_correct(server: dict) -> None:
    with zipfile.ZipFile(RangeFile(lambda: server["url"])) as archive:
        assert archive.read("scene1/video (2).avi") == b"B" * 3_000_000


def test_an_expired_link_is_resolved_again(server: dict) -> None:
    calls = []

    def resolve() -> str:
        calls.append(1)
        return server["url"]

    remote = RangeFile(resolve)
    server["expired"] = True
    with zipfile.ZipFile(remote) as archive:
        assert archive.read("notes.txt") == b"hello"
    assert len(calls) >= 2


def test_a_stored_zip_inside_the_zip_is_read_through_a_window(server: dict) -> None:
    from extract.remote_zip import open_nested

    inner = io.BytesIO()
    with zipfile.ZipFile(inner, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("Home_01/Videos/video (1).avi", b"X" * 500_000)
        archive.writestr("Home_01/Annotation_files/video (1).txt", b"0\n0\n")
    outer = io.BytesIO()
    with zipfile.ZipFile(outer, "w", zipfile.ZIP_STORED) as archive:
        archive.writestr("padding.bin", b"P" * 2_000_000)
        archive.writestr("Home_01.zip", inner.getvalue())
    server["data"] = outer.getvalue()

    with zipfile.ZipFile(RangeFile(lambda: server["url"])) as archive:
        nested = open_nested(archive, "Home_01.zip")
        assert nested.namelist() == [
            "Home_01/Videos/video (1).avi",
            "Home_01/Annotation_files/video (1).txt",
        ]
        assert nested.read("Home_01/Annotation_files/video (1).txt") == b"0\n0\n"
    assert server["sent"] < len(server["data"]) / 2
