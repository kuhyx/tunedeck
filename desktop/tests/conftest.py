"""Shared fixtures: a live wrapper server on a free loopback port, fake core."""

from __future__ import annotations

import threading
from dataclasses import dataclass, field
from typing import TYPE_CHECKING, Any

import pytest

from tunedeck_desktop.server import AppConfig, TunedeckServer, bind

if TYPE_CHECKING:
    from collections.abc import Iterator
    from pathlib import Path

TOKEN = "test-token-123"  # noqa: S105 - fixed test token
INDEX_HTML = b"<!doctype html><title>tunedeck</title>"
WASM = b"\x00asm\x01\x00\x00\x00"


@dataclass
class FakeCore:
    """Records calls and answers like tunedeck_core.api.call would."""

    calls: list[tuple[str, dict[str, Any]]] = field(default_factory=list)
    fail: bool = False

    def __call__(self, method: str, params: dict[str, Any]) -> dict[str, Any]:
        """Echo the call back, or raise when told to."""
        self.calls.append((method, params))
        if self.fail:
            msg = "core exploded"
            raise RuntimeError(msg)
        return {"ok": True, "method": method, "params": params}


@dataclass
class Live:
    """A running server plus the directories it serves."""

    server: TunedeckServer
    core: FakeCore
    web_root: Path
    media_root: Path

    @property
    def port(self) -> int:
        """Port the server actually bound."""
        return int(self.server.server_address[1])


@pytest.fixture
def web_root(tmp_path: Path) -> Path:
    """Build a minimal Flutter-like web root."""
    root = tmp_path / "web"
    (root / "canvaskit").mkdir(parents=True)
    (root / "index.html").write_bytes(INDEX_HTML)
    (root / "canvaskit" / "canvaskit.wasm").write_bytes(WASM)
    return root


@pytest.fixture
def media_root(tmp_path: Path) -> Path:
    """Build the served music directory with one 1000-byte track."""
    root = tmp_path / "music"
    (root / "album").mkdir(parents=True)
    (root / "album" / "track.m4a").write_bytes(bytes(range(250)) * 4)
    return root


@pytest.fixture
def live(web_root: Path, media_root: Path) -> Iterator[Live]:
    """Serve on a free port in a background thread for the test's duration."""
    core = FakeCore()
    config = AppConfig(
        web_root=web_root, media_root=media_root, token=TOKEN, core_call=core
    )
    server = bind(config, preferred_port=None)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        yield Live(server, core, web_root, media_root)
    finally:
        server.shutdown()
        server.server_close()
        thread.join(timeout=5)
