"""Disk guard: refuse a download that would leave the Mac without room to work."""

import shutil
from pathlib import Path

GIB = 1 << 30
DEFAULT_RESERVE = 1 * GIB  # builds, caches and the system keep working


def require_free(path: Path, needed: int, reserve: int = DEFAULT_RESERVE) -> None:
    """Raise OSError unless `needed` bytes fit while `reserve` bytes stay free."""
    path.mkdir(parents=True, exist_ok=True)
    free = shutil.disk_usage(path).free
    if free < needed + reserve:
        raise OSError(
            f"not enough free space: {free / GIB:.1f} GiB free, "
            f"{needed / GIB:.2f} GiB needed plus {reserve / GIB:.1f} GiB reserve"
        )
