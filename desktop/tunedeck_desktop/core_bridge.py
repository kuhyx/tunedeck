"""Configure the shared core for this host and bind its JSON dispatch.

Contract (core/tunedeck_core/api.py, DOCS-api.md): `configure(config)` once,
then `call(method, params) -> dict`, which never raises.

YouTube is on unless this PC blocks it (kuhy, 2027-01-01; was SPEC Q16 = a).
The wrapper only looks at the block in /etc/hosts and never works around it:
while it stands, the core refuses every YouTube method itself.
"""

from __future__ import annotations

import importlib
import ipaddress
import shutil
import socket
import threading
from collections.abc import Callable
from typing import TYPE_CHECKING, Any, cast

if TYPE_CHECKING:
    from pathlib import Path

CoreCall = Callable[[str, dict[str, Any]], dict[str, Any]]

Resolve = Callable[[str], list[str]]

# What search (Innertube) and yt-dlp both need; a block names either.
YOUTUBE_HOSTS = ("www.youtube.com", "youtubei.googleapis.com")


def resolve(host: str) -> list[str]:
    """Every address the system gives for `host` (/etc/hosts included)."""
    infos = socket.getaddrinfo(host, 443, type=socket.SOCK_STREAM)
    return [str(info[4][0]) for info in infos]


def youtube_blocked(lookup: Resolve = resolve) -> bool:
    """Whether a YouTube host is pointed at nowhere (0.0.0.0, ::, loopback).

    A failed lookup is not a block: offline, YouTube stays on and its calls
    report the network error.
    """
    for host in YOUTUBE_HOSTS:
        try:
            addresses = [ipaddress.ip_address(a) for a in lookup(host)]
        except OSError:
            continue
        if any(a.is_unspecified or a.is_loopback for a in addresses):
            return True
    return False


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


def load_core_call(
    state_dir: Path, downloads_dir: Path, lookup: Resolve = resolve
) -> CoreCall:
    """Configure tunedeck_core and return its `call`.

    Core state (RSS subscriptions, feed cache, download jobs) lives in
    `<state_dir>/core`, apart from the wrapper's own url/pid/port files and the
    Chrome profile. Downloads go straight into the served media root, so the
    `path` core reports for a finished download is playable via /media.
    With YouTube on, yt-dlp is fetched or renewed in the background, as the
    phone does at launch.
    """
    api = importlib.import_module("tunedeck_core.api")
    youtube = not youtube_blocked(lookup)
    api.configure(
        {
            "state_dir": str(state_dir / "core"),
            "downloads_dir": str(downloads_dir),
            "youtube_available": youtube,
            **(_youtube_config(state_dir) if youtube else {}),
        }
    )
    core_call = cast("CoreCall", api.call)
    if youtube:
        threading.Thread(
            target=core_call, args=("ytdlp_update", {}), daemon=True
        ).start()
    return core_call
