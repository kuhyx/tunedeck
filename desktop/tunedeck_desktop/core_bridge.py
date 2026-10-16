"""Configure the shared core for this host and bind its JSON dispatch.

Contract (core/tunedeck_core/api.py, DOCS-api.md): `configure(config)` once,
then `call(method, params) -> dict`, which never raises.

The desktop host always configures youtube_available=False (SPEC Q16 = a):
this PC blocks YouTube in /etc/hosts on purpose and the wrapper must never
work around that; the core then refuses every YouTube method itself.
"""

from __future__ import annotations

import importlib
from collections.abc import Callable
from typing import TYPE_CHECKING, Any, cast

if TYPE_CHECKING:
    from pathlib import Path

CoreCall = Callable[[str, dict[str, Any]], dict[str, Any]]

YOUTUBE_AVAILABLE = False


def load_core_call(state_dir: Path, downloads_dir: Path) -> CoreCall:
    """Configure tunedeck_core and return its `call`.

    Core state (RSS subscriptions, feed cache, download jobs) lives in
    `<state_dir>/core`, apart from the wrapper's own url/pid/port files and the
    Chrome profile. Downloads go straight into the served media root, so the
    `path` core reports for a finished download is playable via /media.
    """
    api = importlib.import_module("tunedeck_core.api")
    api.configure(
        {
            "state_dir": str(state_dir / "core"),
            "downloads_dir": str(downloads_dir),
            "youtube_available": YOUTUBE_AVAILABLE,
        }
    )
    return cast("CoreCall", api.call)
