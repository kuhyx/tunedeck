"""Atomic JSON state files inside the host-given state dir."""

from __future__ import annotations

import json
import os
import tempfile
from pathlib import Path
from typing import Any

from tunedeck_core.backup import BACKUP_FILES, mirror_file
from tunedeck_core.errors import Internal

_MIRROR_STATE_DIR: Path | None = None
_MIRROR_BACKUP_DIR: Path | None = None


def read_json(path: Path, default: Any, expect: type) -> Any:
    """Load JSON from ``path``; missing gives ``default``."""
    if not path.exists():
        return default
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        msg = f"corrupt state file {path.name}: {exc}"
        raise Internal(msg) from exc
    if not isinstance(data, expect):
        msg = f"corrupt state file {path.name}: expected {expect.__name__}"
        raise Internal(msg)
    return data


def set_mirror(state_dir: Path | None, backup_dir: Path | None) -> None:
    """Register (or clear) the backup mirror for state files."""
    global _MIRROR_STATE_DIR, _MIRROR_BACKUP_DIR  # noqa: PLW0603
    _MIRROR_STATE_DIR = state_dir
    _MIRROR_BACKUP_DIR = backup_dir


def write_json(path: Path, data: Any) -> None:
    """Write JSON via temp file + os.replace so readers never see partial data."""
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=path.name, suffix=".tmp")
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)
    Path(tmp).replace(path)
    if (
        _MIRROR_STATE_DIR is not None
        and _MIRROR_BACKUP_DIR is not None
        and path.name in BACKUP_FILES
        and path.parent == _MIRROR_STATE_DIR
    ):
        mirror_file(_MIRROR_BACKUP_DIR, path)
