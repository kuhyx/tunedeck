"""The loopback HTTP server that is the desktop half of tunedeck."""

from __future__ import annotations

from dataclasses import dataclass
from http.server import ThreadingHTTPServer
from typing import TYPE_CHECKING

from tunedeck_desktop.covers import fetch_cover
from tunedeck_desktop.handler import Handler

if TYPE_CHECKING:
    from collections.abc import Callable
    from pathlib import Path

    from tunedeck_desktop.core_bridge import CoreCall

LOOPBACK = "127.0.0.1"


@dataclass(frozen=True)
class AppConfig:
    """Everything a request handler needs."""

    web_root: Path
    media_root: Path
    token: str
    core_call: CoreCall
    cover: Callable[[str], tuple[str, bytes] | None] = fetch_cover


class TunedeckServer(ThreadingHTTPServer):
    """ThreadingHTTPServer carrying the app config for its handlers."""

    daemon_threads = True

    def __init__(self, address: tuple[str, int], config: AppConfig) -> None:
        """Bind `address` and remember `config`."""
        self.config = config
        super().__init__(address, Handler)


def bind(config: AppConfig, preferred_port: int | None) -> TunedeckServer:
    """Bind loopback only, preferring the port used last time.

    The port is part of the web origin, and IndexedDB / localStorage are keyed
    by origin: a new port each launch would show the app an empty store. So
    reuse the previous port, and only take a fresh random one if it is busy.
    """
    if preferred_port is not None:
        try:
            return TunedeckServer((LOOPBACK, preferred_port), config)
        except OSError:
            pass
    return TunedeckServer((LOOPBACK, 0), config)
