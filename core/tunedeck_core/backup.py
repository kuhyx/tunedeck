"""Mirror of core JSON state to a backup dir that survives an uninstall."""

from __future__ import annotations

import os
import shutil
import tempfile
from pathlib import Path

BACKUP_FILES = (
    "settings.json",
    "subscriptions.json",
    "queue.json",
    "positions.json",
    "downloads.json",
    "downloads_view.json",
)


def restore(state_dir: Path, backup_dir: Path | None) -> None:
    """Copy backup files into ``state_dir`` when the state file is missing.

    Never overwrite an existing state file. Swallow per-file OSError.
    """
    if backup_dir is None:
        return
    try:
        state_dir.mkdir(parents=True, exist_ok=True)
    except OSError:
        return
    for name in BACKUP_FILES:
        state_path = state_dir / name
        if state_path.exists():
            continue
        backup_path = backup_dir / name
        if not backup_path.exists():
            continue
        try:
            state_path.parent.mkdir(parents=True, exist_ok=True)
            fd, tmp = tempfile.mkstemp(dir=state_path.parent, prefix=name, suffix=".tmp")
            os.close(fd)
            shutil.copyfile(backup_path, tmp)
            Path(tmp).replace(state_path)
        except OSError:
            continue


def mirror_file(backup_dir: Path | None, path: Path) -> None:
    """Atomically copy ``path`` (a state file) into ``backup_dir``."""
    if backup_dir is None:
        return
    if path.name not in BACKUP_FILES:
        return
    try:
        backup_dir.mkdir(parents=True, exist_ok=True)
    except OSError:
        return
    try:
        fd, tmp = tempfile.mkstemp(dir=backup_dir, prefix=path.name, suffix=".tmp")
        os.close(fd)
        shutil.copyfile(path, tmp)
        Path(tmp).replace(backup_dir / path.name)
    except OSError:
        return
