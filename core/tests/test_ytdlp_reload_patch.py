"""Reloading yt-dlp must not stack its urllib3 `_PERCENT_RE` override (2a5323137b09)."""

from __future__ import annotations

import re
import sys
import zipfile
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import pytest
import requests
import urllib3.util.url

from tunedeck_core import ytdlp_runtime as rt

# Verbatim shape of yt_dlp/networking/_requests.py: it wraps urllib3's global
# regex at import time, so every re-import wraps the previous wrapper.
OVERRIDE = """
import urllib3.util.url

class Urllib3PercentREOverride:
    def __init__(self, r):
        self.re = r

    def __getattr__(self, item):
        return self.re.__getattribute__(item)

    def subn(self, repl, string, *args, **kwargs):
        return string, self.re.subn(repl, string, *args, **kwargs)[1]

urllib3.util.url._PERCENT_RE = Urllib3PercentREOverride(urllib3.util.url._PERCENT_RE)
"""


def _zipapp(path: Path) -> Path:
    with zipfile.ZipFile(path, "w") as zf:
        zf.writestr("yt_dlp/__init__.py", OVERRIDE)
        zf.writestr("yt_dlp/utils.py", "")
        zf.writestr("yt_dlp/version.py", "__version__ = '2026.10.29'\n")
    return path


@pytest.fixture
def restore_urllib3() -> Iterator[None]:
    saved_re, saved_path = urllib3.util.url._PERCENT_RE, list(sys.path)
    yield
    urllib3.util.url._PERCENT_RE = saved_re
    for name in [m for m in sys.modules if m == "yt_dlp" or m.startswith("yt_dlp.")]:
        del sys.modules[name]
    sys.path[:] = saved_path


@pytest.mark.usefixtures("restore_urllib3")
def test_reload_keeps_a_single_override(tmp_path: Path) -> None:
    path = _zipapp(tmp_path / "yt-dlp")
    for _ in range(3):
        rt.load_ytdlp(str(path))
    current: Any = urllib3.util.url._PERCENT_RE
    assert isinstance(current.re, re.Pattern)
    # The call ytmusicapi/requests make on every request (urllib3 _idna_encode).
    prepared = requests.Request("GET", "https://music.youtube.com/a%2fb").prepare()
    assert prepared.url == "https://music.youtube.com/a%2fb"


@pytest.mark.usefixtures("restore_urllib3")
def test_unwrap_leaves_unknown_objects_and_missing_urllib3(monkeypatch: pytest.MonkeyPatch) -> None:
    opaque = object()
    urllib3.util.url._PERCENT_RE = opaque  # type: ignore[assignment]
    rt._unwrap_percent_re()
    assert urllib3.util.url._PERCENT_RE is opaque
    monkeypatch.delitem(sys.modules, "urllib3.util.url")
    rt._unwrap_percent_re()
