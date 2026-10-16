"""Filesystem helpers: confined path resolution, content types, copying."""

from __future__ import annotations

import mimetypes
from typing import TYPE_CHECKING, Protocol

if TYPE_CHECKING:
    from pathlib import Path

CHUNK = 64 * 1024


class _Reader(Protocol):
    def read(self, size: int, /) -> bytes: ...


class _Writer(Protocol):
    def write(self, data: bytes, /) -> object: ...


# Explicit types for what the Flutter build and the music dir contain.
# CanvasKit refuses a .wasm served as anything but application/wasm, and the
# platform mimetypes table is missing or wrong for several audio containers.
_TYPES = {
    ".wasm": "application/wasm",
    ".js": "text/javascript",
    ".mjs": "text/javascript",
    ".json": "application/json",
    ".html": "text/html",
    ".m4a": "audio/mp4",
    ".mp4": "audio/mp4",
    ".aac": "audio/aac",
    ".mp3": "audio/mpeg",
    ".opus": "audio/ogg",
    ".ogg": "audio/ogg",
    ".oga": "audio/ogg",
    ".flac": "audio/flac",
    ".wav": "audio/wav",
    ".webm": "audio/webm",
}


def resolve_under(root: Path, rel: str) -> Path | None:
    """Resolve `rel` (relative, or absolute) to a regular file inside `root`.

    Symlinks are resolved first, so a link pointing outside the root is
    refused just like `../`. Returns None for anything not servable.
    """
    if "\x00" in rel:
        return None
    base = root.resolve()
    # Non-strict resolve() never raises on 3.13+: a symlink loop just stays
    # unresolved and then fails is_file().
    candidate = (base / rel).resolve()
    if not candidate.is_relative_to(base) or not candidate.is_file():
        return None
    return candidate


def content_type(path: Path) -> str:
    """Content-Type for a served file, defaulting to octet-stream."""
    known = _TYPES.get(path.suffix.lower())
    guessed = mimetypes.guess_type(path.name)[0]
    return known or guessed or "application/octet-stream"


def copy_range(src: _Reader, dst: _Writer, length: int, chunk: int = CHUNK) -> None:
    """Copy up to `length` bytes; a client hanging up mid-stream is normal.

    Media elements routinely abort a ranged request when seeking, so a broken
    pipe here is not an error worth a traceback.
    """
    remaining = length
    try:
        while remaining > 0:
            data = src.read(min(chunk, remaining))
            if not data:
                return
            dst.write(data)
            remaining -= len(data)
    except BrokenPipeError, ConnectionResetError:
        return
