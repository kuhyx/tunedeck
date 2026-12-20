"""mutagen MP4 tags (title/artist/album/cover) on downloaded .m4a files."""

from __future__ import annotations

import struct
from dataclasses import dataclass
from pathlib import Path
from typing import IO, Any

import mutagen
from mutagen import MutagenError
from mutagen.mp4 import MP4, MP4Cover

from tunedeck_core.errors import Internal

JPEG_MAGIC = b"\xff\xd8\xff"
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
_FIELDS = {"title": "\xa9nam", "artist": "\xa9ART", "album": "\xa9alb"}
_BOX = struct.Struct(">I4s")  # MP4 box header: 32-bit size, type
Box = tuple[int, int]  # (offset, size)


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


def _writable(path: Path) -> tuple[MP4, Any]:
    """Open the file and return it with its tag store (created when the file has none)."""
    audio = _open(path)
    if audio.tags is None:
        audio.add_tags()
    return audio, audio.tags


def tag_m4a(path: Path, tags: Tags) -> None:
    """Write `tags` into the MP4 at `path` (replacing earlier values)."""
    audio, store = _writable(path)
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


def copy_tags(src: Path, dst: Path, fallback: Tags) -> None:
    """Give the .m4a `dst` every MP4 tag of `src`; `fallback` when `src` is no MP4 (an MP3)."""
    try:
        items: dict[str, Any] = dict(MP4(src).tags or {})
    except MutagenError:
        tag_m4a(dst, fallback)
        return
    audio, store = _writable(dst)
    store.update(items)
    audio.save()


def length_s(path: Path) -> float | None:
    """Duration of any audio file mutagen reads (None when it cannot)."""
    try:
        audio = mutagen.File(path)
    except MutagenError, OSError:
        return None
    length = getattr(getattr(audio, "info", None), "length", None)
    return float(length) if length else None


def retitle_m4a(path: Path, title: str) -> None:
    """Replace only the title atom (artist, album and cover stay as they are)."""
    audio, store = _writable(path)
    store[_FIELDS["title"]] = [title]
    audio.save()


def _boxes(fh: IO[bytes], start: int, end: int) -> dict[bytes, Box]:
    """Boxes in [start, end) by type; ValueError on a truncated or 64-bit/to-EOF size."""
    found: dict[bytes, Box] = {}
    off = start
    while off < end:
        fh.seek(off)
        head = fh.read(_BOX.size)
        size, kind = _BOX.unpack(head) if len(head) == _BOX.size else (0, b"")
        if size < _BOX.size or off + size > end:
            msg = f"bad MP4 box at {off}"
            raise ValueError(msg)
        found[kind] = (off, size)
        off += size
    return found


def _tag_bytes(fh: IO[bytes], total: int) -> int:
    off, size = _boxes(fh, 0, total)[b"moov"]
    udta = _boxes(fh, off + _BOX.size, off + size).get(b"udta")
    if udta is None:
        return 0
    kids = _boxes(fh, udta[0] + _BOX.size, udta[0] + udta[1])
    meta = kids.get(b"meta")
    if meta is None:
        return 0
    # mutagen adds the udta itself when the file had none (a YouTube DASH m4a).
    return udta[1] if len(kids) == 1 else meta[1]


def untagged_size(path: Path) -> int | None:
    """Byte size of an .m4a before tag_m4a: the total minus the `moov.udta.meta` tag box.

    Compared with YouTube's format size by audit_downloads. None when the file
    is not a plain 32-bit-sized MP4 (the caller then treats it as a mismatch).
    """
    try:
        with path.open("rb") as fh:
            total = path.stat().st_size
            return total - _tag_bytes(fh, total)
    except OSError, ValueError, KeyError:
        return None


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
