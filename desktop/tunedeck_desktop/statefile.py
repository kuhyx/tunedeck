"""State dir ($XDG_STATE_HOME/tunedeck, 0700) and the files bin/tunedeck reads.

Plain one-value files instead of JSON so the bash launcher can read them with
`$(<file)` and needs no parser:

- `url`  full app URL including `#token=` (secret, 0600; removed on exit)
- `pid`  server pid (removed on exit)
- `port` last bound port (kept, so the next launch reuses the same origin)
"""

from __future__ import annotations

import os
from pathlib import Path
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Mapping

MAX_PORT = 65535


def state_dir(env: Mapping[str, str]) -> Path:
    """Create (if needed) and return the private state directory."""
    base = env.get("XDG_STATE_HOME") or str(Path(env["HOME"]) / ".local" / "state")
    path = Path(base) / "tunedeck"
    path.mkdir(mode=0o700, parents=True, exist_ok=True)
    path.chmod(0o700)  # mkdir's mode is masked by umask and skips existing dirs
    return path


def _write_private(path: Path, text: str) -> None:
    """Atomically write `text` to `path` with mode 0600."""
    tmp = path.with_name(f".{path.name}.tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as fh:
        fh.write(text)
    tmp.replace(path)


def write_running(directory: Path, url: str, port: int, pid: int) -> None:
    """Publish a running server; `url` is written last as the ready signal."""
    _write_private(directory / "port", str(port))
    _write_private(directory / "pid", str(pid))
    _write_private(directory / "url", url)


def clear_running(directory: Path) -> None:
    """Remove the per-launch files; keep `port` for origin stability."""
    for name in ("url", "pid"):
        (directory / name).unlink(missing_ok=True)


def read_last_port(directory: Path) -> int | None:
    """Return the previously bound port, or None if absent or invalid."""
    try:
        text = (directory / "port").read_text().strip()
    except FileNotFoundError:
        return None
    if not text.isdigit() or not 0 < int(text) <= MAX_PORT:
        return None
    return int(text)
