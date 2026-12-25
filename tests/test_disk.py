"""A download is refused before it starts when the disk would be too full."""

from collections import namedtuple
from pathlib import Path

import pytest

from extract.disk import require_free

Usage = namedtuple("Usage", "total used free")


def fake_disk(monkeypatch: pytest.MonkeyPatch, free: int) -> None:
    monkeypatch.setattr("extract.disk.shutil.disk_usage", lambda path: Usage(10**12, 0, free))


def test_enough_space_passes(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> None:
    fake_disk(monkeypatch, 5_000_000_000)
    require_free(tmp_path, needed=1_000_000_000, reserve=1_000_000_000)


def test_the_reserve_is_kept_for_the_system(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> None:
    fake_disk(monkeypatch, 1_500_000_000)
    with pytest.raises(OSError, match="free"):
        require_free(tmp_path, needed=1_000_000_000, reserve=1_000_000_000)
