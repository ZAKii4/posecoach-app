"""Smoke tests: the locked environment is the one we expect."""

import importlib
import sys

import pytest


def test_python_version_is_3_11() -> None:
    assert sys.version_info[:2] == (3, 11)


@pytest.mark.parametrize("module", ["cv2", "mediapipe", "numpy", "sklearn", "posecoach"])
def test_core_dependencies_import(module: str) -> None:
    importlib.import_module(module)
