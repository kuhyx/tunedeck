"""Configure the shared core for this host and bind its JSON dispatch.

Contract (core/tunedeck_core/api.py, DOCS-api.md): `configure(config)` once,
then `call(method, params) -> dict`, which never raises.

YouTube is on. This PC blocks it in /etc/hosts for everything else; kuhy chose
(2027-01-01) that this process alone reaches it, as the phone app does, through
Google's front ends (tunedeck_core/gfe_dns.py). The block itself is untouched.
"""

from __future__ import annotations

import importlib
import shutil
import threading
from collections.abc import Callable
from typing import TYPE_CHECKING, Any, cast

if TYPE_CHECKING:
    from pathlib import Path

CoreCall = Callable[[str, dict[str, Any]], dict[str, Any]]


def _youtube_config(state_dir: Path) -> dict[str, Any]:
    """yt-dlp's home, the login file and the JavaScript runtime yt-dlp needs."""
    store = state_dir / "ytdlp"
    store.mkdir(parents=True, exist_ok=True)
    config: dict[str, Any] = {
        "ytdlp_path": str(store / "yt-dlp.zip"),
        "ytdlp_cachedir": str(store / "cache"),
        "cookies_path": str(state_dir / "core" / "cookies"),
    }
    for runtime in ("deno", "node"):
        if path := shutil.which(runtime):
            return {**config, "js_runtime": runtime, "js_runtime_path": path}
    return config


def load_core_call(state_dir: Path, downloads_dir: Path) -> CoreCall:
    """Configure tunedeck_core and return its `call`.

    Core state (RSS subscriptions, feed cache, download jobs) lives in
    `<state_dir>/core`, apart from the wrapper's own url/pid/port files and the
    Chrome profile. Downloads go straight into the served media root, so the
    `path` core reports for a finished download is playable via /media.
    yt-dlp is fetched or renewed in the background, as the phone does at launch.
    """
    api = importlib.import_module("tunedeck_core.api")
    importlib.import_module("tunedeck_core.gfe_dns").install()
    api.configure(
        {
            "state_dir": str(state_dir / "core"),
            "downloads_dir": str(downloads_dir),
            "youtube_available": True,
            **_youtube_config(state_dir),
        }
    )
    core_call = cast("CoreCall", api.call)
    threading.Thread(target=core_call, args=("ytdlp_update", {}), daemon=True).start()
    return core_call
