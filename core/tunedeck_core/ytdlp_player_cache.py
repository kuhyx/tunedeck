"""Keep yt-dlp's parsed copy of YouTube's player script between songs.

Every extraction must solve a puzzle with that script. Parsing it takes QuickJS
about 9 s of a phone's fastest clock, and most of that is the same for every
song until YouTube ships a new script. yt-dlp can store the parsed script, but
has it switched off because nothing ever deletes the big files: `prune` does.
"""

from __future__ import annotations

import contextlib
import importlib
import json
from pathlib import Path

_SOLVER = "yt_dlp.extractor.youtube.jsc._builtin.ejs"
# YouTube serves a few player scripts side by side.
KEEP = 4
# yt-dlp writes `{"yt-dlp_version": "...", "data": ...}`: the version is in the first bytes.
_HEAD_BYTES = 200


def switch_on() -> bool:
    """Let yt-dlp store the parsed script; False when this yt-dlp has no such switch."""
    try:
        solver = importlib.import_module(_SOLVER).EJSBaseJCP
    except ImportError, AttributeError:
        return False
    if not hasattr(solver, "_ENABLE_PREPROCESSED_PLAYER_CACHE"):
        return False
    solver._ENABLE_PREPROCESSED_PLAYER_CACHE = True  # noqa: SLF001 - yt-dlp has no option for it
    return True


def prune(cachedir: str, version: str) -> None:
    """Delete all but the newest parsed scripts, and any another yt-dlp wrote (other shape)."""
    mark = f'"yt-dlp_version": {json.dumps(version)}'.encode()
    kept: list[tuple[int, Path]] = []
    for path in Path(cachedir, "challenge-solver").glob("player,3A*.json"):
        with contextlib.suppress(OSError):  # a download beside this one may have deleted it
            with path.open("rb") as fh:
                ours = mark in fh.read(_HEAD_BYTES)
            if ours:
                kept.append((path.stat().st_mtime_ns, path))
            else:
                path.unlink()
    for _, path in sorted(kept, reverse=True)[KEEP:]:
        path.unlink(missing_ok=True)
