"""The Android host's delete_exports hook: JSON paths to Kotlin, bytes back."""

from __future__ import annotations

import importlib.util
import json
import sys
from pathlib import Path
from types import ModuleType
from typing import Any

import pytest

HOST = Path(__file__).resolve().parents[2] / "android/app/src/main/python/tunedeck_host.py"


def _host() -> ModuleType:
    spec = importlib.util.spec_from_file_location("tunedeck_host_under_test", HOST)
    assert spec is not None
    assert spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules.pop(spec.name, None)
    spec.loader.exec_module(module)
    return module


class _Listener:
    def __init__(self, answer: Any) -> None:
        self.calls: list[list[str]] = []
        self.answer = answer

    def deleteExports(self, paths_json: str) -> Any:  # noqa: N802 - Kotlin's name
        self.calls.append(json.loads(paths_json))
        if isinstance(self.answer, Exception):
            raise self.answer
        return self.answer


def test_delete_exports_hands_kotlin_the_paths_and_returns_its_bytes() -> None:
    host = _host()
    listener = _Listener(1234)
    host._STATE["listener"] = listener

    assert host._delete_exports(["/f/a.m4a", "/f/b.mp3"]) == 1234
    assert listener.calls == [["/f/a.m4a", "/f/b.mp3"]]


@pytest.mark.parametrize("answer", [RuntimeError("SecurityException"), -1])
def test_delete_exports_failure_or_nonsense_frees_nothing(answer: Any) -> None:
    host = _host()
    host._STATE["listener"] = _Listener(answer)

    assert host._delete_exports(["/f/a.m4a"]) == 0


def test_delete_exports_without_a_listener_is_zero() -> None:
    host = _host()
    host._STATE["listener"] = None

    assert host._delete_exports(["/f/a.m4a"]) == 0
