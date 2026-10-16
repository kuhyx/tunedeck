"""mutagen MP4 tags (title/artist/album/cover) on downloaded .m4a files."""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import Any

import mutagen
from mutagen import MutagenError
from mutagen.mp4 import MP4, MP4Cover

from tunedeck_core.errors import Internal

JPEG_MAGIC = b"\xff\xd8\xff"
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
_FIELDS = {"title": "\xa9nam", "artist": "\xa9ART", "album": "\xa9alb"}


@dataclass(frozen=True)
class Tags:
    """What we write; None fields are removed, unknown cover formats skipped."""

    title: str
    artist: str | None
    album: str | None
    cover: bytes | None


def cover_format(data: bytes) -> int | None:
    """MP4Cover image format for JPEG/PNG bytes (webp etc. are not MP4-legal)."""
    if data.startswith(JPEG_MAGIC):
        return MP4Cover.FORMAT_JPEG
    if data.startswith(PNG_MAGIC):
        return MP4Cover.FORMAT_PNG
    return None


def _open(path: Path) -> MP4:
    try:
        return MP4(path)
    except MutagenError as exc:
        msg = f"cannot tag {path.name}: {exc}"
        raise Internal(msg) from exc


def tag_m4a(path: Path, tags: Tags) -> None:
    """Write `tags` into the MP4 at `path` (replacing earlier values)."""
    audio = _open(path)
    if audio.tags is None:
        audio.add_tags()
    store: Any = audio.tags
    values = {"title": tags.title, "artist": tags.artist, "album": tags.album}
    for name, atom in _FIELDS.items():
        if values[name]:
            store[atom] = [values[name]]
        else:
            store.pop(atom, None)
    fmt = cover_format(tags.cover) if tags.cover else None
    if tags.cover and fmt is not None:
        store["covr"] = [MP4Cover(tags.cover, imageformat=fmt)]
    else:
        store.pop("covr", None)
    audio.save()


def read_m4a(path: Path) -> dict[str, Any]:
    """Read back what tag_m4a wrote (used by tests and downloads_list)."""
    audio = _open(path)
    store: Any = audio.tags or {}
    out: dict[str, Any] = {name: (store.get(atom) or [None])[0] for name, atom in _FIELDS.items()}
    out["duration_s"] = int(getattr(audio.info, "length", 0))
    covers = store.get("covr") or []
    kinds = {MP4Cover.FORMAT_JPEG: "jpeg", MP4Cover.FORMAT_PNG: "png"}
    out["cover"] = kinds.get(covers[0].imageformat) if covers else None
    return out


def _first(tags: Any, key: str) -> str | None:
    values = tags.get(key) if tags is not None else None
    return str(values[0]) if values else None


def read_any(path: Path) -> dict[str, Any]:
    """Best-effort title/artist/album/duration of any audio file (stem as fallback)."""
    try:
        audio = mutagen.File(path, easy=True)
    except MutagenError, OSError:
        audio = None
    tags = getattr(audio, "tags", None)
    length = getattr(getattr(audio, "info", None), "length", None)
    return {
        "title": _first(tags, "title") or path.stem,
        "artist": _first(tags, "artist"),
        "album": _first(tags, "album"),
        "duration_s": int(length) if length is not None else None,
    }
