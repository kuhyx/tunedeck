"""`delete_local`: remove downloaded / found audio files and their index entries."""

from __future__ import annotations

from pathlib import Path
from typing import Any

from tunedeck_core import params as p
from tunedeck_core.core import Core
from tunedeck_core.errors import BadParams

JsonDict = dict[str, Any]


def _allowed(core: Core) -> set[str]:
    """Paths a delete may name: everything downloads_list shows, plus index entries."""
    listed = {str(t["path"]) for t in core.downloads.local_tracks()}
    return listed | {str(t.get("path")) for t in core.downloads.entries()}


def _check(core: Core, paths: list[str]) -> None:
    """BadParams (before anything is deleted) on a path the app does not own.

    Two gates: the path must be one the app lists (so a sponsor sidecar or a
    stray non-audio file is not deletable), and it must resolve inside
    downloads_dir (so neither `..` nor a symlink reaches out of it).
    """
    root = core.config.downloads_dir.resolve()
    allowed = _allowed(core)
    for raw in paths:
        path = Path(raw)
        inside = path.is_absolute() and path.resolve().is_relative_to(root)
        if raw not in allowed or not inside:
            msg = f"not a download: {raw}"
            raise BadParams(msg)


def _unlink(path: Path) -> int | None:
    """Delete `path`; return its size, or None when it was already gone."""
    try:
        size = path.stat().st_size
        path.unlink()
    except FileNotFoundError:
        return None
    return size


def _delete_exports(core: Core, paths: list[str]) -> int:
    """Bytes the host freed deleting its shared copies of `paths` (0 on failure).

    Runs after the private files are gone, so a concurrent MediaStore sync can
    no longer re-export them. A host failure must not fail the delete: the
    private files and index entries are already removed.
    """
    try:
        return max(core.deps.delete_exports(paths), 0)
    except Exception:  # noqa: BLE001 - the host hook is best effort
        return 0


def delete_local(core: Core, params: p.Params) -> JsonDict:
    """Delete files + index entries + Android's shared copies; all-or-nothing on validation."""
    paths = p.str_list(params, "paths")
    _check(core, paths)
    youtube = {
        str(t["path"]): t.get("video_id")
        for t in core.downloads.entries()
        if t.get("source") == "youtube"
    }
    unique = list(dict.fromkeys(paths))
    deleted = freed = 0
    for raw in unique:
        size = _unlink(Path(raw))
        if size is not None:
            deleted += 1
            freed += size
        if video_id := youtube.get(raw):
            (core.config.downloads_dir / f"{video_id}.sponsor.json").unlink(missing_ok=True)
    core.downloads.forget(set(paths))
    # Every path, a file already gone too: its exported copy may still exist.
    freed += _delete_exports(core, unique)
    return {"deleted": deleted, "freed_bytes": freed}
