"""The adapter that configures tunedeck_core for this host and binds call()."""

from __future__ import annotations

import shutil
import sys
import time
import types
from typing import TYPE_CHECKING, Any

import pytest

from tunedeck_desktop.core_bridge import load_core_call

if TYPE_CHECKING:
    from collections.abc import Mapping
    from pathlib import Path


def _fake_api(monkeypatch: pytest.MonkeyPatch) -> dict[str, Any]:
    seen: dict[str, Any] = {}

    def configure(config: Mapping[str, Any]) -> None:
        seen["config"] = dict(config)

    def call(method: str, params: Mapping[str, Any]) -> dict[str, Any]:
        seen["call"] = (method, dict(params))
        seen.setdefault("calls", []).append(method)
        return {"youtube_available": seen["config"]["youtube_available"]}

    api = types.ModuleType("tunedeck_core.api")
    api.configure = configure  # type: ignore[attr-defined]
    api.call = call  # type: ignore[attr-defined]
    monkeypatch.setitem(sys.modules, "tunedeck_core", types.ModuleType("x"))
    monkeypatch.setitem(sys.modules, "tunedeck_core.api", api)
    gfe = types.ModuleType("tunedeck_core.gfe_dns")
    gfe.install = lambda: seen.update(dns=True)  # type: ignore[attr-defined]
    monkeypatch.setitem(sys.modules, "tunedeck_core.gfe_dns", gfe)
    return seen


@pytest.mark.parametrize(
    ("found", "runtime"),
    [(("deno", "node"), "deno"), (("node",), "node"), ((), None)],
)
def test_youtube_is_on_for_this_process_and_ytdlp_is_fetched(
    monkeypatch: pytest.MonkeyPatch,
    tmp_path: Path,
    found: tuple[str, ...],
    runtime: str | None,
) -> None:
    seen = _fake_api(monkeypatch)
    monkeypatch.setattr(
        shutil, "which", lambda name: f"/bin/{name}" if name in found else None
    )
    load_core_call(tmp_path / "state", tmp_path / "music")
    assert seen["dns"] is True
    config = seen["config"]
    assert config["youtube_available"] is True
    assert config["ytdlp_path"] == str(tmp_path / "state" / "ytdlp" / "yt-dlp.zip")
    assert (tmp_path / "state" / "ytdlp").is_dir()
    assert config.get("js_runtime") == runtime
    assert config.get("js_runtime_path") == (f"/bin/{runtime}" if runtime else None)
    for _ in range(100):
        if seen.get("calls"):
            break
        time.sleep(0.01)
    assert seen["calls"] == ["ytdlp_update"]
