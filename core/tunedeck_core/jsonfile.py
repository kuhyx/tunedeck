"""Atomic JSON state files inside the host-given state dir."""

from __future__ import annotations

import json
import os
import tempfile
from pathlib import Path
from typing import Any

from tunedeck_core.errors import Internal


def read_json(path: Path, default: Any, expect: type) -> Any:
    """Load JSON from `path`; missing gives `default`, wrong type/garbage is Internal."""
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


def write_json(path: Path, data: Any) -> None:
    """Write JSON via temp file + os.replace so a crash never leaves half a file."""
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=path.name, suffix=".tmp")
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)
    Path(tmp).replace(path)
