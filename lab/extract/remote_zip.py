"""A read-only file over HTTP range requests, for `zipfile` (one member, not the archive).

Le2i is one zip of 8.95 GB and the disk is nearly full: the archive index and the wanted
videos are read in pieces, and nothing else is stored.
"""

import io
import struct
import urllib.error
import urllib.request
import zipfile
from collections.abc import Callable

CHUNK = 1 << 20  # read ahead: zip readers ask for many small pieces


class RangeFile(io.RawIOBase):
    """`resolve()` returns the current URL; it is called again when a link has expired."""

    def __init__(self, resolve: Callable[[], str]) -> None:
        self._resolve = resolve
        self._url = resolve()
        self._position = 0
        self._cache_start = 0
        self._cache = b""
        self._size = self._probe()

    def _get(self, start: int, end: int) -> tuple[bytes, str]:
        for attempt in (1, 2):
            request = urllib.request.Request(self._url, headers={"Range": f"bytes={start}-{end}"})
            try:
                with urllib.request.urlopen(request, timeout=60) as response:
                    return response.read(), response.headers.get("Content-Range", "")
            except urllib.error.HTTPError as error:
                if attempt == 2 or error.code not in (401, 403):
                    raise
                self._url = self._resolve()  # signed links last a few minutes
        raise AssertionError("unreachable")

    def _probe(self) -> int:
        _, content_range = self._get(0, 0)
        if "/" not in content_range:
            raise ValueError("the server does not support range requests")
        return int(content_range.rsplit("/", 1)[1])

    def readable(self) -> bool:
        return True

    def seekable(self) -> bool:
        return True

    def tell(self) -> int:
        return self._position

    def seek(self, offset: int, whence: int = io.SEEK_SET) -> int:
        base = {io.SEEK_SET: 0, io.SEEK_CUR: self._position, io.SEEK_END: self._size}[whence]
        self._position = max(0, base + offset)
        return self._position

    def readinto(self, buffer: bytearray) -> int:  # type: ignore[override]
        wanted = min(len(buffer), self._size - self._position)
        if wanted <= 0:
            return 0
        cached_end = self._cache_start + len(self._cache)
        if not self._cache_start <= self._position < cached_end:
            end = min(self._position + max(wanted, CHUNK), self._size) - 1
            self._cache, _ = self._get(self._position, end)
            self._cache_start = self._position
        offset = self._position - self._cache_start
        piece = self._cache[offset : offset + wanted]
        buffer[: len(piece)] = piece
        self._position += len(piece)
        return len(piece)


class Window(io.RawIOBase):
    """A slice [start, start + size) of another seekable file."""

    def __init__(self, inner: io.RawIOBase, start: int, size: int) -> None:
        self._inner, self._start, self._size, self._position = inner, start, size, 0

    def readable(self) -> bool:
        return True

    def seekable(self) -> bool:
        return True

    def tell(self) -> int:
        return self._position

    def seek(self, offset: int, whence: int = io.SEEK_SET) -> int:
        base = {io.SEEK_SET: 0, io.SEEK_CUR: self._position, io.SEEK_END: self._size}[whence]
        self._position = max(0, base + offset)
        return self._position

    def readinto(self, buffer: bytearray) -> int:  # type: ignore[override]
        wanted = min(len(buffer), self._size - self._position)
        if wanted <= 0:
            return 0
        self._inner.seek(self._start + self._position)
        data = self._inner.read(wanted) or b""
        buffer[: len(data)] = data
        self._position += len(data)
        return len(data)


def open_nested(archive: zipfile.ZipFile, name: str) -> zipfile.ZipFile:
    """Open a zip stored (not compressed) inside `archive` without reading it whole."""
    info = archive.getinfo(name)
    if info.compress_type != zipfile.ZIP_STORED:
        raise ValueError(f"{name} is compressed: it cannot be read in place")
    raw = archive.fp
    raw.seek(info.header_offset)
    header = raw.read(30)
    name_length, extra_length = struct.unpack("<HH", header[26:30])
    start = info.header_offset + 30 + name_length + extra_length
    return zipfile.ZipFile(Window(raw, start, info.file_size))
